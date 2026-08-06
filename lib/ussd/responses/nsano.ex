defmodule Ussd.Responses.Nsano do
  @moduledoc "Formats a response for the Nsano USSD gateway."

  @behaviour Ussd.Response

  @impl Ussd.Response
  def respond(_context, message, terminating?) do
    %{
      "USSDResp" => %{
        "action" => if(terminating?, do: "prompt", else: "input"),
        "menus" => "",
        "title" => message
      }
    }
  end
end
