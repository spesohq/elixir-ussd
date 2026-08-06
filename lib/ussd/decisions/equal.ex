defmodule Ussd.Decisions.Equal do
  @moduledoc "Matches when the input equals `expected` (numeric-aware: `\"7\"` matches `7`)."

  defstruct [:expected]

  @type t :: %__MODULE__{expected: String.t() | number()}

  @spec new(String.t() | number()) :: t()
  def new(expected), do: %__MODULE__{expected: expected}

  defimpl Ussd.Decision do
    alias Ussd.Decisions.Compare

    def decide(%{expected: expected}, actual), do: Compare.compare(actual, expected) == :eq
  end
end
