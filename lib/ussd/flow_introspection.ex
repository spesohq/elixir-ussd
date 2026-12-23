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

  @spec decision?(term()) :: boolean()
  def decision?(decision), do: Ussd.Decision.impl_for(decision) != nil

  @doc "Human-readable label for a decision struct, e.g. `Equal('1')` or `Between(1, 10)`."
  @spec describe_decision(term()) :: String.t()
  def describe_decision(decision) when not is_struct(decision), do: inspect(decision)

  def describe_decision(decision), do: describe_decision(decision, declared_fields(decision.__struct__))

  @doc false
  @spec describe_decision(struct(), [atom()] | :unknown) :: String.t()
  def describe_decision(decision, fields) do
    name = decision.__struct__ |> Module.split() |> List.last()
    args = format_fields(decision, fields)

    if args == "", do: name, else: "#{name}(#{args})"
  end

  # Elixir 1.13 cannot tell in which order a struct declares its fields.
  defp declared_fields(struct_module) do
    if Version.match?(System.version(), ">= 1.14.0", allow_pre: true),
      do: Enum.map(struct_module.__info__(:struct), & &1.field),
      else: :unknown
  end

  defp format_fields(decision, :unknown) do
    case decision |> Map.from_struct() |> Map.to_list() do
      [{_field, value}] -> format_arg(value)
      fields -> Enum.map_join(fields, ", ", fn {field, value} -> "#{field}: #{format_arg(value)}" end)
    end
  end

  defp format_fields(decision, fields) do
    Enum.map_join(fields, ", ", &(decision |> Map.fetch!(&1) |> format_arg()))
  end

  defp format_arg(value) when is_binary(value), do: "'#{value}'"
  defp format_arg(value) when is_list(value), do: "[#{Enum.map_join(value, ", ", &format_arg/1)}]"
  defp format_arg(value), do: inspect(value)
end
