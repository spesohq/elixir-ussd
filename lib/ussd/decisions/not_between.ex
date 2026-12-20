defmodule Ussd.Decisions.NotBetween do
  @moduledoc "Matches everything `Ussd.Decisions.Between` does not."

  defstruct [:low, :high]

  @type t :: %__MODULE__{low: String.t() | number(), high: String.t() | number()}

  @spec new(String.t() | number(), String.t() | number()) :: t()
  def new(low, high), do: %__MODULE__{low: low, high: high}

  defimpl Ussd.Decision do
    alias Ussd.Decisions.Between

    def decide(%{low: low, high: high}, actual) do
      not Ussd.Decision.decide(Between.new(low, high), actual)
    end
  end
end
