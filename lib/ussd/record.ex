defmodule Ussd.Record do
  @moduledoc """
  Per-session storage, scoped to a `Ussd.Context`'s `uid`/`gid` and backed by a
  pluggable `Ussd.Cache`.

  Every key is namespaced by the caller's `uid`, unless `public: true` is passed, in
  which case it's namespaced by `gid` instead - this is how "continuing" sessions
  hand a value from one `uid` (the expired session) to the next (the redial), and how
  pagination/truncation counters survive a state being re-entered.

      record = Ussd.Record.new(context.uid, context.gid)
      record |> Ussd.Record.set("otp", "1234", ttl: 300)
      record |> Ussd.Record.get("otp")
  """

  alias Ussd.Exceptions.NoEncryptionKeyConfiguredError

  @enforce_keys [:uid, :gid, :cache]
  defstruct [:uid, :gid, :cache]

  @type t :: %__MODULE__{uid: String.t(), gid: String.t(), cache: module()}

  @doc """
  Builds a record scoped to `uid`/`gid`. `cache` overrides `config :ussd, :cache`
  (which itself defaults to `Ussd.Cache.ETS`) for just this record.
  """
  @spec new(String.t(), String.t(), module() | nil) :: t()
  def new(uid, gid, cache \\ nil) do
    %__MODULE__{uid: uid, gid: gid, cache: cache || default_cache()}
  end

  @doc "Whether `key` is currently set. Pass `public: true` to check the `gid`-scoped copy instead of the `uid`-scoped one."
  @spec has?(t(), String.t(), keyword()) :: boolean()
  def has?(%__MODULE__{} = record, key, opts \\ []) do
    record.cache.has?(id(record, key, Keyword.get(opts, :public, false)))
  end

  @doc """
  Stores `value` under `key`.

  Options:

    * `:ttl` - seconds until the value expires; `nil` (default) means it never
      expires on its own
    * `:public` - store under `gid` instead of `uid`, so it's visible to a future
      redial under a different `uid` (default `false`)
  """
  @spec set(t(), String.t(), term(), keyword()) :: :ok
  def set(%__MODULE__{} = record, key, value, opts \\ []) do
    public = Keyword.get(opts, :public, false)
    ttl = Keyword.get(opts, :ttl)
    record.cache.set(id(record, key, public), value, ttl)
  end

  @doc "Like `set/4`, for several `key => value` pairs at once. Same `:ttl`/`:public` options, applied to every key."
  @spec set_many(t(), map() | keyword(), keyword()) :: :ok
  def set_many(%__MODULE__{} = record, values, opts \\ []) do
    Enum.each(values, fn {key, value} -> set(record, to_string(key), value, opts) end)
  end

  @doc "Reads `key`, or `default` if it isn't set (or has expired). See `set/4` for `:public`."
  @spec get(t(), String.t(), term(), keyword()) :: term()
  def get(%__MODULE__{} = record, key, default \\ nil, opts \\ []) do
    record.cache.get(id(record, key, Keyword.get(opts, :public, false)), default)
  end

  @doc "Reads several keys at once, in order, each falling back to `default` if unset."
  @spec get_many(t(), [String.t()], term(), keyword()) :: [term()]
  def get_many(%__MODULE__{} = record, keys, default \\ nil, opts \\ []) do
    Enum.map(keys, &get(record, &1, default, opts))
  end

  @doc """
  Like `set/4`, but encrypts `value` first (AES-256-GCM, keyed by
  `config :ussd, :encryption_key`) so it's unreadable at rest - use for PINs,
  account numbers, and other sensitive values. Read it back with `get_encrypted/4`,
  never with plain `get/4`.
  """
  @spec set_encrypted(t(), String.t(), term(), keyword()) :: :ok
  def set_encrypted(%__MODULE__{} = record, key, value, opts \\ []) do
    set(record, key, encrypt(value), opts)
  end

  @doc "Reads and decrypts a value stored with `set_encrypted/4`, or `default` if it isn't set."
  @spec get_encrypted(t(), String.t(), term(), keyword()) :: term()
  def get_encrypted(%__MODULE__{} = record, key, default \\ nil, opts \\ []) do
    case get(record, key, nil, opts) do
      nil -> default
      ciphertext -> decrypt(ciphertext)
    end
  end

  @doc "The locale last set for this session via `set_locale/3`, or `nil`."
  @spec locale(t()) :: String.t() | nil
  def locale(%__MODULE__{} = record), do: get(record, "__locale__")

  @doc "Persists the caller's chosen locale across requests in this session. Pass `ttl:` in seconds to let it expire."
  @spec set_locale(t(), String.t(), keyword()) :: :ok
  def set_locale(%__MODULE__{} = record, locale, opts \\ []) do
    set(record, "__locale__", locale, Keyword.take(opts, [:ttl]))
  end

  @doc "Adds `amount` (default 1) to `key`, starting from 0 if unset, and returns the new value."
  @spec increment(t(), String.t(), integer(), keyword()) :: integer()
  def increment(%__MODULE__{} = record, key, amount \\ 1, opts \\ []) do
    record.cache.increment(id(record, key, Keyword.get(opts, :public, false)), amount)
  end

  @doc "Subtracts `amount` (default 1) from `key`, starting from 0 if unset, and returns the new value."
  @spec decrement(t(), String.t(), integer(), keyword()) :: integer()
  def decrement(%__MODULE__{} = record, key, amount \\ 1, opts \\ []) do
    record.cache.decrement(id(record, key, Keyword.get(opts, :public, false)), amount)
  end

  @doc "Deletes `key`."
  @spec forget(t(), String.t(), keyword()) :: :ok
  def forget(%__MODULE__{} = record, key, opts \\ []) do
    record.cache.forget(id(record, key, Keyword.get(opts, :public, false)))
  end

  @doc "Deletes several keys at once."
  @spec forget_many(t(), [String.t()], keyword()) :: :ok
  def forget_many(%__MODULE__{} = record, keys, opts \\ []) do
    Enum.each(keys, &forget(record, &1, opts))
  end

  defp id(%__MODULE__{uid: uid, gid: gid}, key, public) do
    "ussd:#{if public, do: gid, else: uid}:#{key}"
  end

  defp default_cache, do: Application.get_env(:ussd, :cache, Ussd.Cache.ETS)

  defp encrypt(value) do
    key = encryption_key()
    iv = :crypto.strong_rand_bytes(12)
    plaintext = :erlang.term_to_binary(value)

    {ciphertext, tag} = :crypto.crypto_one_time_aead(:aes_256_gcm, key, iv, plaintext, "", true)

    Base.encode64(iv <> tag <> ciphertext)
  end

  defp decrypt(encoded) do
    key = encryption_key()
    <<iv::binary-size(12), tag::binary-size(16), ciphertext::binary>> = Base.decode64!(encoded)

    plaintext = :crypto.crypto_one_time_aead(:aes_256_gcm, key, iv, ciphertext, "", tag, false)

    :erlang.binary_to_term(plaintext)
  end

  defp encryption_key do
    case Application.get_env(:ussd, :encryption_key) do
      nil -> raise NoEncryptionKeyConfiguredError
      key -> :crypto.hash(:sha256, key)
    end
  end
end
