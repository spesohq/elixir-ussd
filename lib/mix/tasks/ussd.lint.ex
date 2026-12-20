defmodule Mix.Tasks.Ussd.Lint do
  @shortdoc "Checks a USSD flow for dead ends, broken transitions, and duplicate matches"

  @moduledoc """
      mix ussd.lint
      mix ussd.lint MyApp.Ussd.States.Welcome
      mix ussd.lint --strict

  With no arguments, discovers every compiled module under `config :ussd, :namespace`
  that flags itself `initial: true` (see `use Ussd.State`) and walks from there. Pass
  one or more state modules explicitly to lint a specific flow (or one whose entry
  points aren't flagged initial).

  `--strict` makes warnings (not just errors) fail the command.
  """

  use Mix.Task

  alias Ussd.FlowIntrospection

  @switches [strict: :boolean]

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("compile")
    {opts, argv} = OptionParser.parse!(args, strict: @switches)

    all_states = discover_states()

    roots =
      case argv do
        [] -> Enum.filter(all_states, &initial_state?/1)
        names -> Enum.map(names, &Module.concat([&1]))
      end

    if roots == [] do
      Mix.raise("""
      No root states were given, and none could be discovered automatically under the \
      "ussd.namespace" config (currently #{inspect(Ussd.Generators.namespace())}). \
      Pass one or more state modules explicitly, e.g. mix ussd.lint MyApp.Ussd.States.Welcome\
      """)
    end

    {errors, warnings, visited} =
      Enum.reduce(roots, {[], [], MapSet.new()}, fn root, {errors, warnings, visited} ->
        walk(root, visited, errors, warnings)
      end)

    warnings =
      Enum.reduce(all_states, warnings, fn module, warnings ->
        if MapSet.member?(visited, module) or continue_state?(module) do
          warnings
        else
          message =
            "Not reached from the given root state(s). Remove it if unused, or pass its own " <>
              "entry point to mix ussd.lint if it belongs to a separate flow."

          [{module, message} | warnings]
        end
      end)

    report(Enum.reverse(errors), Enum.reverse(warnings), MapSet.size(visited))

    cond do
      errors != [] -> System.halt(1)
      opts[:strict] && warnings != [] -> System.halt(1)
      true -> :ok
    end
  end

  defp walk(module, visited, errors, warnings) do
    cond do
      MapSet.member?(visited, module) ->
        {errors, warnings, visited}

      not Code.ensure_loaded?(module) ->
        {[{module, "Module does not exist."} | errors], warnings, MapSet.put(visited, module)}

      not FlowIntrospection.routable_module?(module) ->
        {[{module, "Does not implement Ussd.State or Ussd.Action."} | errors], warnings, MapSet.put(visited, module)}

      FlowIntrospection.action_module?(module) and not FlowIntrospection.state_module?(module) ->
        {errors, warnings, MapSet.put(visited, module)}

      true ->
        lint_state(module, MapSet.put(visited, module), errors, warnings)
    end
  end

  defp lint_state(module, visited, errors, warnings) do
    transitions = module.__transitions__()
    back = module.__back__()
    terminate? = module.__terminate__?()

    {errors, warnings} = check_reachability(module, transitions, back, terminate?, errors, warnings)

    Enum.reduce(transitions, {%{}, errors, warnings, visited}, &check_transition(module, &1, &2))
    |> then(fn {_seen, errors, warnings, visited} -> {errors, warnings, visited} end)
  end

  defp check_reachability(module, [], nil, false, errors, warnings) do
    message = "Has no transition/2, back/1 or terminate/0. Reaching this state will always raise Ussd.Exceptions.NextStateNotFoundError."
    {[{module, message} | errors], warnings}
  end

  defp check_reachability(module, [], back, false, errors, warnings) when not is_nil(back) do
    message =
      "Only has back/1, with no transition/2 or terminate/0. Reaching this state will raise " <>
        "NextStateNotFoundError whenever the back-navigation stack is empty."

    {errors, [{module, message} | warnings]}
  end

  defp check_reachability(_module, _transitions, _back, _terminate?, errors, warnings), do: {errors, warnings}

  defp check_transition(module, {decision, to, _callback}, {seen, errors, warnings, visited}) do
    key = FlowIntrospection.describe_decision(decision)

    warnings =
      case seen do
        %{^key => existing_to} ->
          message =
            "Duplicate transition match #{key}. Only the first-declared transition (to #{inspect(existing_to)}) " <>
              "can ever trigger; the one to #{inspect(to)} is unreachable."

          [{module, message} | warnings]

        _no_conflict ->
          warnings
      end

    seen = Map.put_new(seen, key, to)

    cond do
      not Code.ensure_loaded?(to) ->
        {seen, [{module, "transition/2 target #{inspect(to)} does not exist."} | errors], warnings, visited}

      not FlowIntrospection.routable_module?(to) ->
        message = "transition/2 target #{inspect(to)} does not implement Ussd.State or Ussd.Action."
        {seen, [{module, message} | errors], warnings, visited}

      true ->
        {errors, warnings, visited} = walk(to, visited, errors, warnings)
        {seen, errors, warnings, visited}
    end
  end

  defp initial_state?(module), do: function_exported?(module, :__initial__?, 0) and module.__initial__?()
  defp continue_state?(module), do: function_exported?(module, :__continue__?, 0) and module.__continue__?()

  defp discover_states do
    namespace = Ussd.Generators.namespace()

    for module <- compiled_modules(),
        String.starts_with?(inspect(module), namespace <> "."),
        Code.ensure_loaded?(module),
        FlowIntrospection.state_module?(module) do
      module
    end
  end

  # Modules load lazily, so the code server alone does not know about every state yet.
  defp compiled_modules do
    app = Mix.Project.config()[:app]
    if app, do: Application.load(app)

    loaded = Enum.map(:code.all_loaded(), fn {module, _path} -> module end)

    Enum.uniq((app && Application.spec(app, :modules) || []) ++ loaded)
  end

  defp report(errors, warnings, visited_count) do
    if errors != [] do
      Mix.shell().info("")
      Mix.shell().info([:red, :bright, "Errors:"])
      Enum.each(errors, fn {module, message} -> Mix.shell().info([:red, "  x ", :reset, "#{inspect(module)}: #{message}"]) end)
    end

    if warnings != [] do
      Mix.shell().info("")
      Mix.shell().info([:yellow, :bright, "Warnings:"])
      Enum.each(warnings, fn {module, message} -> Mix.shell().info([:yellow, "  ! ", :reset, "#{inspect(module)}: #{message}"]) end)
    end

    Mix.shell().info("")

    if errors == [] and warnings == [] do
      Mix.shell().info("No issues found across #{visited_count} reachable state(s).")
    else
      Mix.shell().info("#{visited_count} reachable state(s), #{length(errors)} error(s), #{length(warnings)} warning(s).")
    end
  end
end
