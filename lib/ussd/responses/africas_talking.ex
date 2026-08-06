defmodule Ussd.Responses.AfricasTalking do
  @moduledoc "Formats a response for the Africa's Talking USSD gateway."

  @behaviour Ussd.Response

  @impl Ussd.Response
  def respond(_context, message, terminating?) do
    prefix = if terminating?, do: "END", else: "CON"
    "#{prefix} #{message}"
  end
end
