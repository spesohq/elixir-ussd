defmodule Mix.Tasks.Ussd.Graph do
  @shortdoc "Renders a Mermaid state diagram of a USSD flow"

  @moduledoc """
      mix ussd.graph MyApp.Ussd.States.Welcome
      mix ussd.graph MyApp.Ussd.States.Welcome --output flow.mmd

  Walks `transition/2` targets from the given state, rendering a
  `stateDiagram-v2` Mermaid diagram. States reached only through a `back/1`
  transition are collapsed into a single "Previous state" node, matching how
  the session's back-stack actually behaves at runtime.
  """

  use Mix.Task

  alias Ussd.FlowIntrospection

  @switches [output: :string]
  @history_id "history"

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("compile")
    {opts, argv} = OptionParser.parse!(args, strict: @switches)

    name =
      Ussd.Generators.single_argument!(
        argv,
        "mix ussd.graph expects a single state module, e.g. mix ussd.graph MyApp.Ussd.States.Welcome"
      )

    initial = Module.concat([name])

    unless Code.ensure_loaded?(initial) do
      Mix.raise("Module #{inspect(initial)} does not exist.")
    end

    {_visited, lines, uses_history?} = walk(initial, MapSet.new(), [], false)
    lines = if uses_history?, do: lines ++ ["#{@history_id} : Previous state"], else: lines
    output = Enum.join(["stateDiagram-v2" | lines], "\n")

    case opts[:output] do
      nil ->
        Mix.shell().info(output)

      path ->
        File.write!(path, output <> "\n")
        Mix.shell().info("Diagram written to #{path}")
    end
  end

  defp walk(module, visited, lines, uses_history?) do
    if MapSet.member?(visited, module) do
      {visited, lines, uses_history?}
    else
      visited = MapSet.put(visited, module)
      id = node_id(module)

      if FlowIntrospection.state_module?(module) do
        lines = lines ++ ["#{id} : #{short_name(module)}"]

        {visited, lines, uses_history?} =
          Enum.reduce(module.__transitions__(), {visited, lines, uses_history?}, fn {decision, to, _callback},
                                                                                      {visited, lines, uses_history?} ->
            lines = lines ++ ["#{id} --> #{node_id(to)} : #{FlowIntrospection.describe_decision(decision)}"]
            walk(to, visited, lines, uses_history?)
          end)

        {lines, uses_history?} =
          case module.__back__() do
            nil ->
              {lines, uses_history?}

            {decision, _callback} ->
              {lines ++ ["#{id} --> #{@history_id} : #{FlowIntrospection.describe_decision(decision)}"], true}
          end

        lines = if module.__terminate__?(), do: lines ++ ["#{id} --> [*]"], else: lines

        {visited, lines, uses_history?}
      else
        {visited, lines ++ ["#{id} : #{short_name(module)} (dynamic)"], uses_history?}
      end
    end
  end

  defp node_id(module), do: module |> inspect() |> String.replace(".", "_")
  defp short_name(module), do: module |> inspect() |> String.split(".") |> List.last()
end
