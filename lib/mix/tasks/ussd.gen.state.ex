defmodule Mix.Tasks.Ussd.Gen.State do
  @shortdoc "Generates a Ussd.State module"

  @moduledoc """
  Generates a new `Ussd.State` module.

      mix ussd.gen.state Welcome
      mix ussd.gen.state Welcome --initial
      mix ussd.gen.state Confirm --continue

  Writes to `lib/<namespace>/states/<name>.ex`, where `<namespace>` defaults to
  `<YourApp>.Ussd` (override with `config :ussd, :namespace, "MyApp.Ussd"`).
  """

  use Mix.Task

  @switches [initial: :boolean, continue: :boolean, force: :boolean]

  @impl Mix.Task
  def run(args) do
    {opts, argv} = OptionParser.parse!(args, strict: @switches)

    name =
      Ussd.Generators.single_argument!(
        argv,
        "mix ussd.gen.state expects a single state name, e.g. mix ussd.gen.state Welcome"
      )

    module = Ussd.Generators.module_name("States", name)
    target = Ussd.Generators.target_path("States", name)

    use_opts =
      [initial: opts[:initial], continue: opts[:continue]]
      |> Enum.filter(fn {_key, value} -> value end)
      |> Enum.map_join(", ", fn {key, _value} -> "#{key}: true" end)

    use_directive = if use_opts == "", do: "use Ussd.State", else: "use Ussd.State, #{use_opts}"

    assigns = [module: module, use_directive: use_directive, continue?: opts[:continue] || false]

    Ussd.Generators.generate("ussd.gen.state.ex.eex", target, assigns, opts[:force] || false)
  end
end
