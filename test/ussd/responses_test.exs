defmodule Ussd.ResponsesTest do
  use ExUnit.Case, async: true

  alias Ussd.Context
  alias Ussd.Responses.{AfricasTalking, Arkesel, Moolre, Nalo, Nsano, Speso}

  setup do
    {:ok, context: Context.new("uid-1", "233200000000", "1")}
  end

  test "AfricasTalking prefixes CON/END", %{context: context} do
    assert AfricasTalking.respond(context, "Welcome", false) == "CON Welcome"
    assert AfricasTalking.respond(context, "Bye", true) == "END Bye"
  end

  test "Speso maps action to prompt/end", %{context: context} do
    assert Speso.respond(context, "Welcome", false) == %{"message" => "Welcome", "action" => "prompt"}
    assert Speso.respond(context, "Bye", true) == %{"message" => "Bye", "action" => "end"}
  end

  test "Nalo includes uid/gid/input and inverted MSGTYPE", %{context: context} do
    assert Nalo.respond(context, "Welcome", false) == %{
             "USERID" => "uid-1",
             "MSISDN" => "233200000000",
             "USERDATA" => "1",
             "MSG" => "Welcome",
             "MSGTYPE" => true
           }

    assert Nalo.respond(context, "Bye", true)["MSGTYPE"] == false
  end

  test "Nsano nests the response under USSDResp with an inverted action", %{context: context} do
    assert Nsano.respond(context, "Welcome", false) == %{
             "USSDResp" => %{"action" => "input", "menus" => "", "title" => "Welcome"}
           }

    assert Nsano.respond(context, "Bye", true)["USSDResp"]["action"] == "prompt"
  end

  test "Moolre maps reply to the inverse of terminating", %{context: context} do
    assert Moolre.respond(context, "Welcome", false) == %{"message" => "Welcome", "reply" => true}
    assert Moolre.respond(context, "Bye", true) == %{"message" => "Bye", "reply" => false}
  end

  test "Arkesel includes sessionID/msisdn and continueSession", %{context: context} do
    assert Arkesel.respond(context, "Welcome", false) == %{
             "sessionID" => "uid-1",
             "userID" => nil,
             "msisdn" => "233200000000",
             "message" => "Welcome",
             "continueSession" => true
           }
  end
end
