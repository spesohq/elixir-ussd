defmodule Ussd.Responses.Nalo do
  @moduledoc "Formats a response for the Nalo USSD gateway."

  @behaviour Ussd.Response

  @impl Ussd.Response
  def respond(context, message, terminating?) do
    %{
      "USERID" => Ussd.Context.uid(context),
      "MSISDN" => Ussd.Context.gid(context),
      "USERDATA" => Ussd.Context.input(context),
      "MSG" => message,
      "MSGTYPE" => !terminating?
    }
  end
end
