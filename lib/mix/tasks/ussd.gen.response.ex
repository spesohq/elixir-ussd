defmodule Mix.Tasks.Ussd.Gen.Response do
  @shortdoc "Generates a Ussd.Response module"

  @moduledoc """
  Generates a new `Ussd.Response` module.

      mix ussd.gen.response MyGateway

  Writes to `lib/<namespace>/responses/<name>.ex`.
  """

  use Mix.Task

  @switches [force: :boolean]

  @impl Mix.Task
  def run(args) do
    {opts, argv} = OptionParser.parse!(args, strict: @switches)

    name =
      Ussd.Generators.single_argument!(
        argv,
        "mix ussd.gen.response expects a single response name, e.g. mix ussd.gen.response MyGateway"
      )

    module = Ussd.Generators.module_name("Responses", name)
    target = Ussd.Generators.target_path("Responses", name)

    Ussd.Generators.generate("ussd.gen.response.ex.eex", target, [module: module], opts[:force] || false)
  end
end
