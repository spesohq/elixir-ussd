defmodule Ussd.Decisions.IsNumeric do
  @moduledoc "Matches when the input parses fully as an integer or float."

  defstruct []

  @type t :: %__MODULE__{}

  @spec new() :: t()
  def new, do: %__MODULE__{}

  defimpl Ussd.Decision do
    alias Ussd.Decisions.Compare

    def decide(_decision, actual), do: match?({:ok, _number}, Compare.parse_number(actual))
  end
end
