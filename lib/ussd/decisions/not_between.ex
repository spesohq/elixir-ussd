defmodule Ussd.Decisions.NotBetween do
  @moduledoc "Matches when the input is outside `[low, high]` (numeric-aware)."

  defstruct [:low, :high]

  @type t :: %__MODULE__{low: String.t() | number(), high: String.t() | number()}

  @spec new(String.t() | number(), String.t() | number()) :: t()
  def new(low, high), do: %__MODULE__{low: low, high: high}

  defimpl Ussd.Decision do
    alias Ussd.Decisions.Compare

    def decide(%{low: low, high: high}, actual) do
      Compare.compare(actual, low) == :lt or Compare.compare(actual, high) == :gt
    end
  end
end
