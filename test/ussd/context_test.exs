defmodule Ussd.ContextTest do
  use ExUnit.Case, async: true

  alias Ussd.Context
  alias Ussd.Exceptions.{GlobalIdentifierEmptyError, UniqueIdentifierEmptyError}

  test "new/3 builds a context" do
    context = Context.new("uid-1", "gid-1", "1")

    assert Context.uid(context) == "uid-1"
    assert Context.gid(context) == "gid-1"
    assert Context.input(context) == "1"
  end

  test "new/3 raises when uid is empty" do
    assert_raise UniqueIdentifierEmptyError, fn -> Context.new("", "gid-1", "1") end
  end

  test "new/3 raises when gid is empty" do
    assert_raise GlobalIdentifierEmptyError, fn -> Context.new("uid-1", "", "1") end
  end

  test "with_bag/2 and get/2 round-trip extra values" do
    context =
      "uid-1"
      |> Context.new("gid-1", "1")
      |> Context.with_bag(%{phone: "0200000000"})

    assert Context.get(context, :phone) == "0200000000"
    assert Context.get(context, :missing) == nil
  end
end
