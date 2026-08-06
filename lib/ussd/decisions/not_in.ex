defmodule Ussd.Decisions.NotIn do
  @moduledoc "Matches when the input equals none of `values` (numeric-aware)."

  defstruct [:values]

  @type t :: %__MODULE__{values: [String.t() | number()]}

  @spec new([String.t() | number()]) :: t()
  def new(values) when is_list(values), do: %__MODULE__{values: values}

  defimpl Ussd.Decision do
    alias Ussd.Decisions.Compare

    def decide(%{values: values}, actual) do
      Enum.all?(values, &(Compare.compare(actual, &1) != :eq))
    end
  end
end
