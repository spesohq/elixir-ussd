defmodule Ussd.Responses.Arkesel do
  @moduledoc """
  Formats a response for the Arkesel USSD gateway.

  `userID` comes from `config :ussd, :arkesel_user_id` (Arkesel's equivalent of the
  Laravel package's `services.arkesel.ussd_user_id` config value).
  """

  @behaviour Ussd.Response

  @impl Ussd.Response
  def respond(context, message, terminating?) do
    %{
      "sessionID" => Ussd.Context.uid(context),
      "userID" => Application.get_env(:ussd, :arkesel_user_id),
      "msisdn" => Ussd.Context.gid(context),
      "message" => message,
      "continueSession" => !terminating?
    }
  end
end
