defmodule Mix.Tasks.Ussd.Gen.Decision do
  @shortdoc "Generates a Ussd.Decision struct + protocol implementation"

  @moduledoc """
  Generates a new `Ussd.Decision` implementation.

      mix ussd.gen.decision EvenLength

  Writes to `lib/<namespace>/decisions/<name>.ex`.
  """

  use Mix.Task

  @switches [force: :boolean]

  @impl Mix.Task
  def run(args) do
    {opts, argv} = OptionParser.parse!(args, strict: @switches)

    name =
      Ussd.Generators.single_argument!(
        argv,
        "mix ussd.gen.decision expects a single decision name, e.g. mix ussd.gen.decision EvenLength"
      )

    module = Ussd.Generators.module_name("Decisions", name)
    target = Ussd.Generators.target_path("Decisions", name)

    Ussd.Generators.generate("ussd.gen.decision.ex.eex", target, [module: module], opts[:force] || false)
  end
end
