defmodule Mix.Tasks.Ussd.Gen.ExceptionHandler do
  @shortdoc "Generates a Ussd.ExceptionHandler module"

  @moduledoc """
  Generates a new `Ussd.ExceptionHandler` module.

      mix ussd.gen.exception_handler Default

  Writes to `lib/<namespace>/exception_handlers/<name>.ex`.
  """

  use Mix.Task

  @switches [force: :boolean]

  @impl Mix.Task
  def run(args) do
    {opts, argv} = OptionParser.parse!(args, strict: @switches)

    name =
      Ussd.Generators.single_argument!(
        argv,
        "mix ussd.gen.exception_handler expects a single name, e.g. mix ussd.gen.exception_handler Default"
      )

    module = Ussd.Generators.module_name("ExceptionHandlers", name)
    target = Ussd.Generators.target_path("ExceptionHandlers", name)

    Ussd.Generators.generate("ussd.gen.exception_handler.ex.eex", target, [module: module], opts[:force] || false)
  end
end
