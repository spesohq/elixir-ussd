defmodule Ussd.Cache do
  @moduledoc """
  The storage contract `Ussd.Record` (and therefore session state) is built on.

  Ship your own implementation (backed by Redis, `:cachex`, Mnesia, ...) and point
  `Ussd.Record` at it via `config :ussd, :cache, MyApp.UssdCache`, or via
  `Ussd.use_store/2` per-request. The default, `Ussd.Cache.ETS`, is process-local and
  fine for a single node; anything multi-node needs a shared backend.
  """

  @type key :: String.t()
  @type ttl :: pos_integer() | nil

  @doc "Reads `key`, or `default` if it's unset or has expired."
  @callback get(key(), default :: term()) :: term()

  @doc "Stores `value` under `key`. `ttl`, in seconds, is `nil` when the value should never expire on its own."
  @callback set(key(), value :: term(), ttl()) :: :ok

  @doc "Whether `key` is currently set (and not expired)."
  @callback has?(key()) :: boolean()

  @doc "Adds `amount` to `key`, treating an unset key as starting from 0, and returns the new value."
  @callback increment(key(), amount :: integer()) :: integer()

  @doc "Subtracts `amount` from `key`, treating an unset key as starting from 0, and returns the new value."
  @callback decrement(key(), amount :: integer()) :: integer()

  @doc "Deletes `key`."
  @callback forget(key()) :: :ok
end
