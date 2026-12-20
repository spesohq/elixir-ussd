defmodule Ussd.Decisions.Compare do
  @moduledoc false

  @spec compare(String.t(), String.t() | number()) :: :lt | :eq | :gt | :not_a_number
  def compare(actual, expected) when is_binary(actual) do
    expected_string = to_string(expected)

    case {parse_number(actual), parse_number(expected_string)} do
      {{:ok, a}, {:ok, b}} -> do_compare(a, b)
      # As text, "7#" would count as between 1 and 100.
      {:error, {:ok, _expected}} -> :not_a_number
      _ -> do_compare(actual, expected_string)
    end
  end

  defp do_compare(a, b) when a < b, do: :lt
  defp do_compare(a, b) when a > b, do: :gt
  defp do_compare(_a, _b), do: :eq

  @spec parse_number(String.t()) :: {:ok, number()} | :error
  def parse_number(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} ->
        {:ok, int}

      _not_an_integer ->
        case Float.parse(value) do
          {float, ""} -> {:ok, float}
          _not_a_number -> :error
        end
    end
  end
end
