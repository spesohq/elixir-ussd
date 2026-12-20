defmodule Ussd.Decisions.Between do
  @moduledoc """
  Matches when `low <= input <= high` (numeric-aware, so `Between.new(1, 10)` matches
  `"9"` and `"10"` correctly instead of comparing them as strings).

  With numeric bounds, input that is not a number, such as `"1#"`, never matches.
  """

  defstruct [:low, :high]

  @type t :: %__MODULE__{low: String.t() | number(), high: String.t() | number()}

  @spec new(String.t() | number(), String.t() | number()) :: t()
  def new(low, high), do: %__MODULE__{low: low, high: high}

  defimpl Ussd.Decision do
    alias Ussd.Decisions.Compare

    def decide(%{low: low, high: high}, actual) do
      Compare.compare(actual, low) in [:eq, :gt] and Compare.compare(actual, high) in [:lt, :eq]
    end
  end
end
