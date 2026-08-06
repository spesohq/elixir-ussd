defmodule Ussd.TestDslTest do
  use ExUnit.Case, async: false

  import Ussd.Test

  test "walking a flow screen by screen with the fluent test DSL" do
    build(EngineTest.Welcome)
    |> start()
    |> assert_see("Welcome")
    |> assert_not_terminated()
    |> input("1")
    |> assert_see("Enter amount")
    |> input("anything")
    |> assert_see("Thank you")
    |> assert_terminated()
  end

  test "acting_as/2 keeps independent actors' sessions isolated and restores them on switch-back" do
    first = build(EngineTest.Welcome) |> start() |> input("1") |> assert_see("Enter amount")
    first_actor = first.actor

    first
    |> acting_as("second-caller")
    |> assert_see("Welcome")
    |> assert_not_terminated()
    |> acting_as(first_actor)
    |> assert_see("Enter amount")
  end

  test "assert_record_has/3 and assert_record_missing/2 inspect the session record" do
    session =
      build(EngineTest.Welcome)
      |> start()
      |> assert_record_missing("nope")

    assert_raise ExUnit.AssertionError, fn -> assert_record_has(session, "nope") end
  end

  test "assert_context_has/3 accepts a predicate function" do
    build(EngineTest.Welcome)
    |> start()
    |> assert_context_has(:missing_key, &is_nil/1)
  end
end
