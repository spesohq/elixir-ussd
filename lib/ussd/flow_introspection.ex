defmodule Ussd.FlowIntrospection do
  @moduledoc false

  @spec state_module?(module()) :: boolean()
  def state_module?(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :__transitions__, 0)
  end

  @spec action_module?(module()) :: boolean()
  def action_module?(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :execute, 1)
  end

  @spec routable_module?(module()) :: boolean()
  def routable_module?(module), do: state_module?(module) or action_module?(module)

  @doc "Human-readable label for a decision struct, e.g. `Equal('1')` or `Between(1, 10)`."
  @spec describe_decision(struct()) :: String.t()
  def describe_decision(decision) do
    struct_module = decision.__struct__
    name = struct_module |> Module.split() |> List.last()

    args =
      struct_module.__info__(:struct)
      |> Enum.map_join(", ", fn %{field: field} -> Map.fetch!(decision, field) |> format_arg() end)

    if args == "", do: name, else: "#{name}(#{args})"
  end

  defp format_arg(value) when is_binary(value), do: "'#{value}'"
  defp format_arg(value) when is_list(value), do: "[#{Enum.map_join(value, ", ", &format_arg/1)}]"
  defp format_arg(%Regex{} = value), do: inspect(value)
  defp format_arg(value), do: to_string(value)
end
