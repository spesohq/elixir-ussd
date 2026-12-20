defmodule Ussd.Decisions.LessThanOrEqualTo do
  @moduledoc "Matches when the input is less than or equal to `expected` (numeric-aware)."

  defstruct [:expected]

  @type t :: %__MODULE__{expected: String.t() | number()}

  @spec new(String.t() | number()) :: t()
  def new(expected), do: %__MODULE__{expected: expected}

  defimpl Ussd.Decision do
    alias Ussd.Decisions.Compare

    def decide(%{expected: expected}, actual), do: Compare.compare(actual, expected) in [:lt, :eq]
  end
end
