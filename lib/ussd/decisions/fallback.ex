defmodule Ussd.Decisions.Fallback do
  @moduledoc "Always matches. Use as the last `transition/2` in a state to give it a default route."

  defstruct []

  @type t :: %__MODULE__{}

  @spec new() :: t()
  def new, do: %__MODULE__{}

  defimpl Ussd.Decision do
    def decide(_decision, _actual), do: true
  end
end
