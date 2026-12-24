defmodule Mix.Tasks.Ussd.Simulate do
  @shortdoc "Interactively simulates a USSD session in the terminal"

  @moduledoc """
      mix ussd.simulate MyApp.Ussd.States.Welcome
      mix ussd.simulate MyApp.Ussd.States.Welcome --phone 233200000000 --response Ussd.Responses.AfricasTalking

  Options:

    * `--phone` - the subscriber identifier to simulate (random by default)
    * `--with KEY=VALUE` - extra context bag values, repeatable
    * `--configurator MODULE` - a `Ussd.Configurator` to apply, repeatable
    * `--response MODULE` - a `Ussd.Response` to preview the gateway payload alongside the message
    * `--continuing-mode start|continue|confirm` (default `start`)
    * `--continuing-state MODULE` - required when `--continuing-mode=confirm`
    * `--continuing-ttl SECONDS`
    * `--store MODULE` - a `Ussd.Cache` implementation to use

  Type `:restart` to drop the call without ending the session, `:exit` to hang up.
  """

  use Mix.Task

  @switches [
    phone: :string,
    with: :keep,
    configurator: :keep,
    response: :string,
    continuing_mode: :string,
    continuing_state: :string,
    continuing_ttl: :integer,
    store: :string
  ]

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("compile")
    Mix.Task.run("app.start")

    {opts, argv} = OptionParser.parse!(args, strict: @switches)

    name =
      Ussd.Generators.single_argument!(
        argv,
        "mix ussd.simulate expects a single state module, e.g. mix ussd.simulate MyApp.Ussd.States.Welcome"
      )

    initial = Module.concat([name])

    unless Code.ensure_loaded?(initial) do
      Mix.raise("Module #{inspect(initial)} does not exist.")
    end

    continuing_mode = parse_continuing_mode(opts[:continuing_mode] || "start")
    continuing_state = opts[:continuing_state] && Module.concat([opts[:continuing_state]])

    if continuing_mode == :confirm and is_nil(continuing_state) do
      Mix.raise("--continuing-state is required when --continuing-mode=confirm.")
    end

    gid = opts[:phone] || random_id()

    state = %{
      initial: initial,
      continuing_mode: continuing_mode,
      continuing_state: continuing_state,
      continuing_ttl: opts[:continuing_ttl],
      store: opts[:store] && Module.concat([opts[:store]]),
      configurators: opts |> Keyword.get_values(:configurator) |> Enum.map(&Module.concat([&1])),
      response_module: opts[:response] && Module.concat([opts[:response]]),
      bag: opts |> Keyword.get_values(:with) |> parse_with(),
      gid: gid,
      uid: random_id(),
      input: "",
      dialed: ""
    }

    Mix.shell().info("Simulating #{inspect(initial)} as #{gid}.")
    Mix.shell().info("Type :restart to drop the call without ending the session, :exit to hang up.")

    loop(state)
  end

  defp loop(state) do
    context = Ussd.Context.with_bag(Ussd.Context.new(state.uid, state.gid, state.input), state.bag)

    ussd =
      Ussd.build(context)
      |> Ussd.use_initial_state(state.initial)
      |> Ussd.use_continuing_state(state.continuing_mode, state.continuing_ttl, state.continuing_state)
      |> maybe_use_store(state.store)
      |> apply_configurators(state.configurators)
      |> Ussd.use_response(fn _context, message, terminating? -> {message, terminating?} end)

    {message, terminating?} = Ussd.run(ussd)

    render_screen(message, state.dialed, terminating?)
    if state.response_module, do: render_payload(state.response_module, context, message, terminating?)

    if terminating? do
      handle_terminated(state)
    else
      handle_prompt(state)
    end
  end

  defp maybe_use_store(ussd, nil), do: ussd
  defp maybe_use_store(ussd, store), do: Ussd.use_store(ussd, store)

  defp apply_configurators(ussd, configurators), do: Enum.reduce(configurators, ussd, &Ussd.use_configurator(&2, &1))

  defp handle_terminated(state) do
    case read_line("Press enter to dial again, or type :exit to quit\n> ") do
      :exit -> :ok
      reply -> if exit_command?(reply), do: :ok, else: loop(reset(state))
    end
  end

  defp handle_prompt(state) do
    case read_line("Reply\n> ") do
      :exit ->
        :ok

      reply ->
        cond do
          exit_command?(reply) ->
            :ok

          String.downcase(reply) == ":restart" ->
            Mix.shell().info("Call dropped.")
            loop(reset(state))

          true ->
            loop(%{state | input: reply, dialed: dial(state.dialed, reply)})
        end
    end
  end

  defp dial("", reply), do: reply
  defp dial(dialed, reply), do: "#{dialed}*#{reply}"

  defp reset(state), do: %{state | uid: random_id(), input: "", dialed: ""}
  defp exit_command?(reply), do: String.downcase(reply) in [":exit", "exit"]

  defp read_line(prompt) do
    case IO.gets(prompt) do
      :eof -> :exit
      {:error, _reason} -> :exit
      data -> String.trim(data)
    end
  end

  defp render_screen(message, dialed, terminating?) do
    lines = message |> String.split("\n") |> Enum.flat_map(&Ussd.Wordwrap.chunks(&1, 40))
    lines = if lines == [], do: [""], else: lines
    width = lines |> Enum.map(&String.length/1) |> Enum.max() |> max(20)

    Mix.shell().info("")
    if dialed != "", do: Mix.shell().info("*#{dialed}#")
    Mix.shell().info("+" <> String.duplicate("-", width + 2) <> "+")
    Enum.each(lines, fn line -> Mix.shell().info("| #{pad(line, width)} |") end)
    Mix.shell().info("+" <> String.duplicate("-", width + 2) <> "+")
    if terminating?, do: Mix.shell().info("[ session ended ]")
  end

  defp pad(line, width), do: line <> String.duplicate(" ", max(0, width - String.length(line)))

  defp render_payload(response_module, context, message, terminating?) do
    if Code.ensure_loaded?(response_module) and function_exported?(response_module, :respond, 3) do
      Mix.shell().info("Gateway payload: #{inspect(response_module.respond(context, message, terminating?))}")
    else
      Mix.shell().info("Response module #{inspect(response_module)} does not implement Ussd.Response.")
    end
  end

  defp parse_with(pairs) do
    Enum.reduce(pairs, %{}, fn pair, acc ->
      case String.split(pair, "=", parts: 2) do
        [key, value] -> Map.put(acc, key, value)
        [key] -> Map.put(acc, key, nil)
      end
    end)
  end

  defp parse_continuing_mode("start"), do: :start
  defp parse_continuing_mode("continue"), do: :continue
  defp parse_continuing_mode("confirm"), do: :confirm

  defp parse_continuing_mode(other) do
    Mix.raise("Invalid --continuing-mode #{inspect(other)}, expected start, continue or confirm.")
  end

  defp random_id, do: :crypto.strong_rand_bytes(6) |> Base.encode16(case: :lower)
end
