defmodule Ussd.RecordTest do
  use ExUnit.Case, async: false

  alias Ussd.Exceptions.NoEncryptionKeyConfiguredError
  alias Ussd.Record

  setup do
    suffix = System.unique_integer([:positive])
    {:ok, uid: "uid-#{suffix}", gid: "gid-#{suffix}"}
  end

  test "set/3 and get/2 round-trip a value scoped to uid", %{uid: uid, gid: gid} do
    record = Record.new(uid, gid)
    Record.set(record, "otp", "1234")

    assert Record.get(record, "otp") == "1234"
    assert Record.get(Record.new("someone-else", gid), "otp") == nil
  end

  test "public: true scopes a value to gid instead of uid, shared across sessions", %{uid: uid, gid: gid} do
    record_a = Record.new(uid, gid)
    record_b = Record.new("a-different-uid", gid)

    Record.set(record_a, "shared", "value", public: true)

    assert Record.get(record_b, "shared", nil, public: true) == "value"
    assert Record.get(record_b, "shared") == nil
  end

  test "set_many/2 and get_many/2 handle several keys at once", %{uid: uid, gid: gid} do
    record = Record.new(uid, gid)
    Record.set_many(record, %{"a" => 1, "b" => 2})

    assert Record.get_many(record, ["a", "b", "c"]) == [1, 2, nil]
  end

  test "increment/3 and decrement/3", %{uid: uid, gid: gid} do
    record = Record.new(uid, gid)

    assert Record.increment(record, "count") == 1
    assert Record.increment(record, "count", 4) == 5
    assert Record.decrement(record, "count", 2) == 3
  end

  test "forget/2 removes a value", %{uid: uid, gid: gid} do
    record = Record.new(uid, gid)
    Record.set(record, "x", "y")
    assert Record.has?(record, "x")

    Record.forget(record, "x")
    refute Record.has?(record, "x")
  end

  test "set_locale/3 can expire", %{uid: uid, gid: gid} do
    record = Record.new(uid, gid)

    Record.set_locale(record, "fr", ttl: 1)
    assert Record.locale(record) == "fr"

    Process.sleep(1100)
    assert Record.locale(record) == nil
  end

  test "locale/1 and set_locale/2", %{uid: uid, gid: gid} do
    record = Record.new(uid, gid)
    assert Record.locale(record) == nil

    Record.set_locale(record, "fr")
    assert Record.locale(record) == "fr"
  end

  test "set_encrypted/4 and get_encrypted/4 round-trip without exposing plaintext", %{uid: uid, gid: gid} do
    Application.put_env(:ussd, :encryption_key, "test-secret-key")
    on_exit(fn -> Application.delete_env(:ussd, :encryption_key) end)

    record = Record.new(uid, gid)
    Record.set_encrypted(record, "pin", "0000")

    assert Record.get_encrypted(record, "pin") == "0000"
    refute Record.get(record, "pin") == "0000"
  end

  test "set_encrypted/4 raises without a configured encryption key", %{uid: uid, gid: gid} do
    Application.delete_env(:ussd, :encryption_key)
    record = Record.new(uid, gid)

    assert_raise NoEncryptionKeyConfiguredError, fn -> Record.set_encrypted(record, "pin", "0000") end
  end
end
