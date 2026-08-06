defmodule Ussd.DecisionsTest do
  use ExUnit.Case, async: true

  alias Ussd.Decision

  alias Ussd.Decisions.{
    Between,
    Equal,
    Fallback,
    GreaterThan,
    GreaterThanOrEqualTo,
    In,
    IsNumeric,
    Length,
    LessThan,
    LessThanOrEqualTo,
    NotBetween,
    NotEqual,
    NotIn,
    Regex
  }

  test "Equal matches numerically, not lexicographically" do
    assert Decision.decide(Equal.new("1"), "1")
    assert Decision.decide(Equal.new(10), "10")
    refute Decision.decide(Equal.new("1"), "2")
  end

  test "NotEqual is the inverse of Equal" do
    refute Decision.decide(NotEqual.new("1"), "1")
    assert Decision.decide(NotEqual.new("1"), "2")
  end

  test "Between matches an inclusive numeric range even past single digits" do
    decision = Between.new(1, 10)

    assert Decision.decide(decision, "1")
    assert Decision.decide(decision, "10")
    assert Decision.decide(decision, "9")
    refute Decision.decide(decision, "11")
    refute Decision.decide(decision, "0")
  end

  test "NotBetween is the inverse of Between" do
    decision = NotBetween.new(1, 10)

    refute Decision.decide(decision, "5")
    assert Decision.decide(decision, "11")
    assert Decision.decide(decision, "0")
  end

  test "GreaterThan/GreaterThanOrEqualTo/LessThan/LessThanOrEqualTo compare numerically" do
    assert Decision.decide(GreaterThan.new(9), "10")
    refute Decision.decide(GreaterThan.new(10), "10")
    assert Decision.decide(GreaterThanOrEqualTo.new(10), "10")
    assert Decision.decide(LessThan.new(10), "9")
    refute Decision.decide(LessThan.new(10), "10")
    assert Decision.decide(LessThanOrEqualTo.new(10), "10")
  end

  test "In/NotIn match against a list of values" do
    decision = In.new(["1", "2", 3])

    assert Decision.decide(decision, "1")
    assert Decision.decide(decision, "3")
    refute Decision.decide(decision, "4")

    assert Decision.decide(NotIn.new(["1", "2"]), "9")
    refute Decision.decide(NotIn.new(["1", "2"]), "1")
  end

  test "IsNumeric matches integers and floats only" do
    assert Decision.decide(IsNumeric.new(), "42")
    assert Decision.decide(IsNumeric.new(), "4.2")
    refute Decision.decide(IsNumeric.new(), "abc")
    refute Decision.decide(IsNumeric.new(), "4a")
  end

  test "Length matches exact character count" do
    assert Decision.decide(Length.new(4), "1234")
    refute Decision.decide(Length.new(4), "123")
  end

  test "Regex matches against a compiled pattern" do
    decision = Regex.new(~r/^[0-9]{4}$/)

    assert Decision.decide(decision, "1234")
    refute Decision.decide(decision, "12a4")
  end

  test "Fallback always matches" do
    assert Decision.decide(Fallback.new(), "anything")
  end
end
