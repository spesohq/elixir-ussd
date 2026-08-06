defmodule Mix.Tasks.Ussd.Gen.Configurator do
  @shortdoc "Generates a Ussd.Configurator module"

  @moduledoc """
  Generates a new `Ussd.Configurator` module.

      mix ussd.gen.configurator Default

  Writes to `lib/<namespace>/configurators/<name>.ex`.
  """

  use Mix.Task

  @switches [force: :boolean]

  @impl Mix.Task
  def run(args) do
    {opts, argv} = OptionParser.parse!(args, strict: @switches)

    name =
      Ussd.Generators.single_argument!(
        argv,
        "mix ussd.gen.configurator expects a single configurator name, e.g. mix ussd.gen.configurator Default"
      )

    module = Ussd.Generators.module_name("Configurators", name)
    target = Ussd.Generators.target_path("Configurators", name)

    Ussd.Generators.generate("ussd.gen.configurator.ex.eex", target, [module: module], opts[:force] || false)
  end
end
