defmodule Ussd.WordwrapTest do
  use ExUnit.Case, async: true

  alias Ussd.Wordwrap

  test "packs words greedily up to width" do
    assert Wordwrap.chunks("the quick brown fox", 10) == ["the quick", "brown fox"]
  end

  test "keeps the lines of a menu, and breaks between them" do
    assert Wordwrap.chunks("one\ntwo\nthree", 100) == ["one\ntwo\nthree"]
    assert Wordwrap.chunks("1.Airtime\n2.Data\n3.Bills\n4.Help", 18) == ["1.Airtime\n2.Data", "3.Bills\n4.Help"]
  end

  test "counts characters, not bytes" do
    assert Wordwrap.chunks("éééé éé", 4) == ["éééé", "éé"]
  end

  test "hard-splits a single word longer than width" do
    assert Wordwrap.chunks("supercalifragilistic", 10) == ["supercalif", "ragilistic"]
  end

  test "returns a single empty chunk for blank content" do
    assert Wordwrap.chunks("", 10) == [""]
    assert Wordwrap.chunks("   ", 10) == [""]
  end
end
