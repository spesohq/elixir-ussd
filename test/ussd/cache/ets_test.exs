defmodule Ussd.Cache.ETSTest do
  use ExUnit.Case, async: true

  alias Ussd.Cache.ETS

  defp unique_key(label), do: "test:#{label}:#{System.unique_integer([:positive])}"

  test "set/2 and get/2 round-trip a value with no expiry" do
    key = unique_key("roundtrip")
    assert ETS.get(key, :missing) == :missing

    ETS.set(key, "hello")
    assert ETS.get(key) == "hello"
    assert ETS.has?(key)
  end

  test "get/2 returns the default once the ttl has elapsed" do
    key = unique_key("ttl")
    ETS.set(key, "value", 1)

    assert ETS.get(key) == "value"
    assert ETS.has?(key)

    Process.sleep(1_100)

    assert ETS.get(key, :expired) == :expired
    refute ETS.has?(key)
  end

  test "increment/1 and decrement/1 start from the given amount and accumulate" do
    key = unique_key("counter")

    assert ETS.increment(key) == 1
    assert ETS.increment(key) == 2
    assert ETS.increment(key, 5) == 7
    assert ETS.decrement(key, 3) == 4
  end

  test "forget/1 removes a value" do
    key = unique_key("forget")
    ETS.set(key, "value")
    assert ETS.has?(key)

    ETS.forget(key)
    refute ETS.has?(key)
  end

  test "the periodic sweep reclaims expired entries even without a read" do
    key = unique_key("sweep")
    ETS.set(key, "value", 1)

    Process.sleep(1_100)
    send(Ussd.Cache.ETS, :sweep)
    Process.sleep(50)

    assert :ets.lookup(:ussd_cache, key) == []
  end
end
