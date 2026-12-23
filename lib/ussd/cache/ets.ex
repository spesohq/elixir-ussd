defmodule Ussd.Cache.ETS do
  @moduledoc """
  Default `Ussd.Cache` implementation: a supervised GenServer owning a public, named
  ETS table.

  Unlike the table the old `Ussd.Record` used directly, entries here carry a real
  expiry: reads lazily drop expired entries, and a periodic sweep (every
  `config :ussd, :cache_sweep_interval, :timer.minutes(1)`, default one minute)
  reclaims sessions nobody ever explicitly closed - the previous implementation kept
  every session in memory forever unless the flow ended with an explicit "prompt"
  action.
  """

  use GenServer

  @behaviour Ussd.Cache

  @table :ussd_cache

  @doc """
  Starts the cache's supervised GenServer. Accepts `:sweep_interval` (milliseconds)
  to override `config :ussd, :cache_sweep_interval` for this one process - normally
  you don't call this yourself; Ussd.Application starts it as part of the app's
  supervision tree.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl Ussd.Cache
  def get(key, default \\ nil) do
    now = System.monotonic_time(:millisecond)

    case :ets.lookup(@table, key) do
      [{^key, value, nil}] ->
        value

      [{^key, value, expires_at}] when expires_at > now ->
        value

      [{^key, _value, _expires_at} = expired] ->
        # Only this exact entry: another process may have just stored a new value.
        :ets.delete_object(@table, expired)
        default

      [] ->
        default
    end
  end

  @impl Ussd.Cache
  def has?(key) do
    get(key, :__ussd_cache_miss__) != :__ussd_cache_miss__
  end

  @impl Ussd.Cache
  def set(key, value, ttl \\ nil) do
    GenServer.call(__MODULE__, {:set, key, value, ttl})
  end

  @impl Ussd.Cache
  def increment(key, amount \\ 1) do
    GenServer.call(__MODULE__, {:shift, key, amount})
  end

  @impl Ussd.Cache
  def decrement(key, amount \\ 1) do
    GenServer.call(__MODULE__, {:shift, key, -amount})
  end

  @impl Ussd.Cache
  def forget(key) do
    :ets.delete(@table, key)
    :ok
  end

  @impl GenServer
  def init(opts) do
    :ets.new(@table, [:named_table, :public, :set])

    interval = Keyword.get(opts, :sweep_interval, sweep_interval())
    Process.send_after(self(), :sweep, interval)

    {:ok, %{interval: interval}}
  end

  @impl GenServer
  def handle_call({:set, key, value, ttl}, _from, state) do
    expires_at = ttl && System.monotonic_time(:millisecond) + ttl * 1000
    :ets.insert(@table, {key, value, expires_at})
    {:reply, :ok, state}
  end

  def handle_call({:shift, key, amount}, _from, state) do
    now = System.monotonic_time(:millisecond)

    new_value =
      case :ets.lookup(@table, key) do
        [{^key, value, expires_at}] when is_number(value) and (is_nil(expires_at) or expires_at > now) ->
          new_value = value + amount
          :ets.insert(@table, {key, new_value, expires_at})
          new_value

        _missing_expired_or_not_a_number ->
          :ets.insert(@table, {key, amount, nil})
          amount
      end

    {:reply, new_value, state}
  end

  @impl GenServer
  def handle_info(:sweep, %{interval: interval} = state) do
    now = System.monotonic_time(:millisecond)

    expired =
      :ets.foldl(
        fn
          {key, _value, expires_at}, acc when is_integer(expires_at) and expires_at < now -> [key | acc]
          _entry, acc -> acc
        end,
        [],
        @table
      )

    Enum.each(expired, &:ets.delete(@table, &1))

    Process.send_after(self(), :sweep, interval)
    {:noreply, state}
  end

  defp sweep_interval, do: Application.get_env(:ussd, :cache_sweep_interval, :timer.minutes(1))
end
