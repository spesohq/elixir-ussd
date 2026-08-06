defmodule Ussd.Decisions.Regex do
  @moduledoc "Matches when the input matches `pattern`, e.g. `Regex.new(~r/^[0-9]{4}$/)`."

  defstruct [:pattern]

  @type t :: %__MODULE__{pattern: Regex.t()}

  @spec new(Regex.t()) :: t()
  def new(%Regex{} = pattern), do: %__MODULE__{pattern: pattern}

  defimpl Ussd.Decision do
    def decide(%{pattern: pattern}, actual), do: Regex.match?(pattern, actual)
  end
end
