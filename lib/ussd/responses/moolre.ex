defmodule Ussd.Responses.Moolre do
  @moduledoc "Formats a response for the Moolre USSD gateway."

  @behaviour Ussd.Response

  @impl Ussd.Response
  def respond(_context, message, terminating?) do
    %{"message" => message, "reply" => !terminating?}
  end
end
