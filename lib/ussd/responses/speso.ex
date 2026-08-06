defmodule Ussd.Responses.Speso do
  @moduledoc "Formats a response for the Speso USSD gateway."

  @behaviour Ussd.Response

  @impl Ussd.Response
  def respond(_context, message, terminating?) do
    %{"message" => message, "action" => (if terminating?, do: "end", else: "prompt")}
  end
end
