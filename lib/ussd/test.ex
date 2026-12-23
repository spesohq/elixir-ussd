defmodule Ussd.Test do
  @moduledoc """
  A fluent helper for exercising a USSD flow end-to-end in ExUnit tests, mirroring a
  caller dialing in and replying screen by screen.

      import Ussd.Test

      test "buying airtime" do
        build(MyApp.States.Welcome)
        |> start()
        |> assert_see("Welcome")
        |> input("1")
        |> assert_see("Enter amount")
        |> input("5")
        |> assert_terminated()
      end

  `assert_see/2` and `assert_terminated/1` work against the default test response
  (a `{message, terminating?}` tuple) or against a configured `use_response/2` whose
  result looks like `%{message: ..., terminating: ...}`. Anything else is matched
  against its `inspect/1`'d form, which still substring-matches for `assert_see/2`
  but leaves the terminating flag unknown - prefer the default response unless
  you're specifically testing a `Ussd.Response` formatter.

  Each `acting_as/2` name gets its own session id and its own remembered screen, so
  switching between callers and back doesn't lose or mix up either one's state.
  """

  import ExUnit.Assertions

  defstruct initial_state: nil,
            continuing_mode: :start,
            continuing_ttl: nil,
            continuing_state: nil,
            store: nil,
            configurators: [],
            response: nil,
            exception_handler: nil,
            bag: %{},
            actor: nil,
            actors: %{},
            started?: false

  @type t :: %__MODULE__{}

  @doc "Starts configuring a test session for `initial_state`."
  @spec build(module()) :: t()
  def build(initial_state) do
    %__MODULE__{initial_state: initial_state, actor: random_id()}
  end

  @doc "Configures resumable-session behavior for this test session - see `Ussd.use_continuing_state/4`."
  @spec use_continuing_state(t(), Ussd.ContinuingMode.t(), pos_integer() | nil, module() | nil) :: t()
  def use_continuing_state(%__MODULE__{} = test, mode, ttl \\ nil, continuing_state \\ nil) do
    %{test | continuing_mode: mode, continuing_ttl: ttl, continuing_state: continuing_state}
  end

  @doc "Applies a `Ussd.Configurator` to every dispatch in this test session."
  @spec use_configurator(t(), module()) :: t()
  def use_configurator(%__MODULE__{} = test, configurator) do
    %{test | configurators: test.configurators ++ [configurator]}
  end

  @doc "Overrides the response formatter under test, instead of the DSL's own default `{message, terminating?}` tuple."
  @spec use_response(t(), module() | function()) :: t()
  def use_response(%__MODULE__{} = test, response), do: %{test | response: response}

  @doc "Overrides the exception handler under test."
  @spec use_exception_handler(t(), module() | function()) :: t()
  def use_exception_handler(%__MODULE__{} = test, handler), do: %{test | exception_handler: handler}

  @doc "Overrides which `Ussd.Cache` implementation this test session's `Ussd.Record` calls use."
  @spec use_store(t(), module()) :: t()
  def use_store(%__MODULE__{} = test, store), do: %{test | store: store}

  @doc "Sets the extra `Ussd.Context` bag values every dispatch in this session sees."
  @spec additional(t(), map()) :: t()
  def additional(%__MODULE__{} = test, bag) when is_map(bag), do: %{test | bag: bag}

  @doc """
  Switches which simulated caller is dialing in. Assertions and `input/2` after this
  apply to `actor`. The first time a given name is used it dials in fresh (like
  `start/2`); switching back to a name used before restores exactly what that caller
  last saw, with no re-dispatch.
  """
  @spec acting_as(t(), String.t()) :: t()
  def acting_as(%__MODULE__{} = test, actor) do
    test = %{test | actor: actor}
    if Map.has_key?(test.actors, actor), do: test, else: test |> put_actor(actor) |> dispatch("")
  end

  @doc "Dials in for the first time, optionally with an initial `input` (e.g. a shortcode)."
  @spec start(t(), String.t()) :: t()
  def start(%__MODULE__{started?: false} = test, input \\ "") do
    test |> put_actor(test.actor) |> Map.put(:started?, true) |> dispatch(input)
  end

  @doc "Replies with `input`, as if the caller typed it and pressed send."
  @spec input(t(), String.t()) :: t()
  def input(%__MODULE__{started?: true} = test, input), do: dispatch(test, input)

  @doc """
  Simulates the current actor redialing after a dropped call: sleeps for
  `ttl_seconds` (plus a small buffer, so a `continuing_ttl` of a matching or shorter
  duration actually expires), then dispatches `input` under a brand-new session id
  for the same caller - the same thing a real "new dial, same phone number" looks
  like to `Ussd.use_continuing_state/4`. Keep TTLs short in tests - this really
  sleeps the test process.
  """
  @spec timeout(t(), pos_integer(), String.t()) :: t()
  def timeout(%__MODULE__{started?: true} = test, ttl_seconds, input \\ "") do
    Process.sleep(ttl_seconds * 1000 + 50)
    test = update_actor(test, &%{&1 | uid: random_id()})
    dispatch(test, input)
  end

  @doc "Asserts the current screen's message contains `expected`. Returns `test` unchanged so it chains."
  @spec assert_see(t(), String.t()) :: t()
  def assert_see(%__MODULE__{} = test, expected) do
    message = current(test).message

    assert message && String.contains?(message, expected),
           "expected the screen to contain #{inspect(expected)}, got #{inspect(message)}"

    test
  end

  @doc "Asserts the session ended on the last dispatch."
  @spec assert_terminated(t()) :: t()
  def assert_terminated(%__MODULE__{} = test) do
    assert current(test).terminating?, "expected the session to have ended, but it is still awaiting input"
    test
  end

  @doc "Asserts the session is still awaiting input after the last dispatch."
  @spec assert_not_terminated(t()) :: t()
  def assert_not_terminated(%__MODULE__{} = test) do
    refute current(test).terminating?, "expected the session to still be awaiting input, but it ended"
    test
  end

  @doc """
  Asserts `key` is present in the `Ussd.Context` bag from the last dispatch.
  With no `expectation`, just asserts it's non-nil; pass a value to compare
  equality, or a 1-arity function to assert a predicate against it.
  """
  @spec assert_context_has(t(), term(), term() | (term() -> boolean()) | nil) :: t()
  def assert_context_has(%__MODULE__{} = test, key, expectation \\ nil) do
    assert_value(Ussd.Context.get(current(test).context, key), expectation, "context is missing key #{inspect(key)}")
    test
  end

  @doc "Asserts `key` is absent (or `nil`) in the `Ussd.Context` bag from the last dispatch."
  @spec assert_context_missing(t(), term()) :: t()
  def assert_context_missing(%__MODULE__{} = test, key) do
    assert is_nil(Ussd.Context.get(current(test).context, key)), "context has unexpected key #{inspect(key)}"
    test
  end

  @doc "Asserts `key` is set on the current actor's `Ussd.Record`. See `assert_context_has/3` for `expectation`."
  @spec assert_record_has(t(), String.t(), term() | (term() -> boolean()) | nil) :: t()
  def assert_record_has(%__MODULE__{} = test, key, expectation \\ nil) do
    assert_value(Ussd.Record.get(record(test), key), expectation, "record is missing key #{inspect(key)}")
    test
  end

  @doc "Asserts `key` is unset on the current actor's `Ussd.Record`."
  @spec assert_record_missing(t(), String.t()) :: t()
  def assert_record_missing(%__MODULE__{} = test, key) do
    assert is_nil(Ussd.Record.get(record(test), key)), "record has unexpected key #{inspect(key)}"
    test
  end

  defp assert_value(actual, nil, missing_message), do: assert(not is_nil(actual), missing_message)
  defp assert_value(actual, expectation, _missing) when is_function(expectation, 1), do: assert(expectation.(actual))
  defp assert_value(actual, expectation, _missing), do: assert(actual == expectation)

  defp current(test), do: Map.fetch!(test.actors, test.actor)

  defp record(test) do
    %{uid: uid, gid: gid} = current(test)
    record = Ussd.Record.new(uid, gid, test.store)

    case Ussd.Record.get(record, "__heal__") do
      nil -> record
      resumed_uid -> Ussd.Record.new(resumed_uid, gid, test.store)
    end
  end

  defp put_actor(test, actor) do
    default = %{uid: random_id(), gid: random_id(), message: nil, terminating?: nil, context: nil, result: nil}
    %{test | actors: Map.put_new_lazy(test.actors, actor, fn -> default end)}
  end

  defp update_actor(test, fun) do
    %{test | actors: Map.update!(test.actors, test.actor, fun)}
  end

  defp dispatch(test, input) do
    %{uid: uid, gid: gid} = current(test)
    context = Ussd.Context.with_bag(Ussd.Context.new(uid, gid, input), test.bag)

    ussd =
      Ussd.build(context)
      |> Ussd.use_initial_state(test.initial_state)
      |> Ussd.use_continuing_state(test.continuing_mode, test.continuing_ttl, test.continuing_state)
      |> apply_optional(test.store, &Ussd.use_store/2)
      |> apply_optional(test.exception_handler, &Ussd.use_exception_handler/2)
      |> apply_configurators(test.configurators)
      |> Ussd.use_response(test.response || fn _context, message, terminating? -> {message, terminating?} end)

    result = Ussd.run(ussd)
    {message, terminating?} = extract(result)

    update_actor(test, &%{&1 | message: message, terminating?: terminating?, context: context, result: result})
  end

  defp extract({message, terminating?}) when is_binary(message) and is_boolean(terminating?), do: {message, terminating?}
  defp extract(%{message: message, terminating: terminating?}), do: {message, terminating?}
  defp extract(other), do: {inspect(other), nil}

  defp apply_optional(ussd, nil, _fun), do: ussd
  defp apply_optional(ussd, value, fun), do: fun.(ussd, value)

  defp apply_configurators(ussd, configurators), do: Enum.reduce(configurators, ussd, &Ussd.use_configurator(&2, &1))

  defp random_id, do: :crypto.strong_rand_bytes(6) |> Base.encode16(case: :lower)
end
