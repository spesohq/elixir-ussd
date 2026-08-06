defmodule Mix.Tasks.Ussd.Gen.Action do
  @shortdoc "Generates a Ussd.Action module"

  @moduledoc """
  Generates a new `Ussd.Action` module.

      mix ussd.gen.action LoadAccount

  Writes to `lib/<namespace>/actions/<name>.ex`.
  """

  use Mix.Task

  @switches [force: :boolean]

  @impl Mix.Task
  def run(args) do
    {opts, argv} = OptionParser.parse!(args, strict: @switches)

    name =
      Ussd.Generators.single_argument!(
        argv,
        "mix ussd.gen.action expects a single action name, e.g. mix ussd.gen.action LoadAccount"
      )

    module = Ussd.Generators.module_name("Actions", name)
    target = Ussd.Generators.target_path("Actions", name)

    Ussd.Generators.generate("ussd.gen.action.ex.eex", target, [module: module], opts[:force] || false)
  end
end
