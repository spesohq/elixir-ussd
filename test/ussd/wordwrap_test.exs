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

  test "never cuts a menu option that fits in one part" do
    assert Wordwrap.chunks("This is long text\n1. Buy now\n0. Back", 21) == ["This is long text", "1. Buy now\n0. Back"]
    assert Wordwrap.chunks("Café moulu très fin\n1. Acheter\n0. Retour", 22) == ["Café moulu très fin", "1. Acheter\n0. Retour"]
    assert Wordwrap.chunks("Beans\none two three four\n1. Buy", 17) == ["Beans\none two", "three four\n1. Buy"]
    assert Wordwrap.chunks("Beans\r\n1. Buy now\r\n0. Back", 12) == ["Beans", "1. Buy now", "0. Back"]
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
