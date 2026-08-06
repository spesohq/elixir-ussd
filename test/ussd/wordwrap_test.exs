defmodule Ussd.WordwrapTest do
  use ExUnit.Case, async: true

  alias Ussd.Wordwrap

  test "packs words greedily up to width" do
    assert Wordwrap.chunks("the quick brown fox", 10) == ["the quick", "brown fox"]
  end

  test "treats newlines as breakable whitespace" do
    assert Wordwrap.chunks("one\ntwo\nthree", 100) == ["one two three"]
  end

  test "hard-splits a single word longer than width" do
    assert Wordwrap.chunks("supercalifragilistic", 10) == ["supercalif", "ragilistic"]
  end

  test "returns a single empty chunk for blank content" do
    assert Wordwrap.chunks("", 10) == [""]
    assert Wordwrap.chunks("   ", 10) == [""]
  end
end
