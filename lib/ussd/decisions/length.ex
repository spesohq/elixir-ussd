defmodule Ussd.Decisions.Length do
  @moduledoc "Matches when the input is exactly `length` characters long."

  defstruct [:length]

  @type t :: %__MODULE__{length: non_neg_integer()}

  @spec new(non_neg_integer()) :: t()
  def new(length) when is_integer(length) and length >= 0, do: %__MODULE__{length: length}

  defimpl Ussd.Decision do
    def decide(%{length: length}, actual), do: String.length(actual) == length
  end
end
