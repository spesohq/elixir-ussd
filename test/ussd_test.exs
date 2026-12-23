defmodule EngineTest.Welcome do
  use Ussd.State, initial: true

  alias Ussd.Decisions.Equal

  transition Equal.new("1"), to: EngineTest.Airtime
  transition Equal.new("9"), to: EngineTest.SubMenu

  @impl Ussd.State
  def render(_context) do
    Ussd.Menu.build() |> Ussd.Menu.line("Welcome") |> Ussd.Menu.text("1. Airtime")
  end
end

defmodule EngineTest.SubMenu do
  use Ussd.State

  alias Ussd.Decisions.{Equal, Fallback}

  back(Equal.new("0"))
  transition Fallback.new(), to: __MODULE__

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Sub menu")
end

defmodule EngineTest.Airtime do
  use Ussd.State

  alias Ussd.Decisions.{Equal, Fallback}

  back(Equal.new("0"))
  transition Fallback.new(), to: EngineTest.Confirm

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Enter amount")
end

defmodule EngineTest.Confirm do
  use Ussd.State

  terminate()

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Thank you")
end

defmodule EngineTest.DeadEnd do
  use Ussd.State

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Nowhere to go")
end

defmodule EngineTest.Catalog do
  use Ussd.State
  use Ussd.Pagination, per_page: 2

  alias Ussd.Decisions.{Equal, Fallback}

  paginate(next: Equal.new("#"), previous: Equal.new("0"))
  transition Fallback.new(), to: EngineTest.Detail

  @impl Ussd.Pagination
  def get_items(_context), do: ["A", "B", "C", "D", "E"]

  @impl Ussd.State
  def render(context) do
    Ussd.Menu.build() |> Ussd.Menu.listing(get_items(context), page: current_page(context), per_page: 2)
  end
end

defmodule EngineTest.Detail do
  use Ussd.State

  terminate()

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Detail")
end

defmodule EngineTest.LongText do
  use Ussd.State

  alias Ussd.Decisions.{Equal, Fallback}

  truncate(limit: 10, ending: "More", more: Equal.new("#"))
  transition Fallback.new(), to: EngineTest.AfterLong

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("one two three four five")
end

defmodule EngineTest.AfterLong do
  use Ussd.State

  terminate()

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Done")
end

defmodule EngineTest.PassThrough do
  @behaviour Ussd.Action

  @impl Ussd.Action
  def execute(_context), do: EngineTest.PassThrough2
end

defmodule EngineTest.PassThrough2 do
  @behaviour Ussd.Action

  @impl Ussd.Action
  def execute(_context), do: EngineTest.Welcome
end

defmodule EngineTest.ConfirmResume do
  use Ussd.State, continue: true

  @impl Ussd.ContinueState
  def confirm, do: Ussd.Decisions.Equal.new("1")

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Resume?")
end

defmodule EngineTest.Amount do
  use Ussd.State, initial: true

  alias Ussd.Decisions.{Between, Equal, Fallback}

  back Equal.new("0")
  transition Between.new(1, 100), to: EngineTest.Bought
  transition Fallback.new(), to: __MODULE__

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("How much?")
end

defmodule EngineTest.Slow do
  use Ussd.State

  transition Ussd.Decisions.Fallback.new(), to: EngineTest.Amount

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Slow")
end

defmodule EngineTest.Bought do
  use Ussd.State
  terminate()

  @impl Ussd.State
  def render(context), do: Ussd.Menu.build() |> Ussd.Menu.text("Bought #{Ussd.Context.input(context)}")
end

defmodule EngineTest.Raises do
  use Ussd.State
  terminate()

  @impl Ussd.State
  def render(_context), do: raise("secret database details")
end

defmodule EngineTest.Gettext do
  use Gettext.Backend, otp_app: :ussd
end

defmodule EngineTest.ShowsLocale do
  use Ussd.State

  transition Ussd.Decisions.Fallback.new(), to: __MODULE__, callback: &EngineTest.ShowsLocale.use_french/1

  def use_french(context) do
    Ussd.Record.new(Ussd.Context.uid(context), Ussd.Context.gid(context)) |> Ussd.Record.set_locale("fr")
  end

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text(Gettext.get_locale(EngineTest.Gettext))
end

defmodule EngineTest.Configurator do
  @behaviour Ussd.Configurator

  @impl Ussd.Configurator
  def configure(ussd), do: Ussd.use_response(ussd, fn _context, message, terminating? -> {:custom, message, terminating?} end)
end

defmodule EngineTest.AskName do
  use Ussd.State, initial: true

  transition Ussd.Decisions.Fallback.new(), to: EngineTest.Greet, callback: &__MODULE__.save_name/1

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Your name?")

  def save_name(context) do
    Ussd.Record.new(Ussd.Context.uid(context), Ussd.Context.gid(context))
    |> Ussd.Record.set("name", Ussd.Context.input(context), ttl: 60)
  end
end

defmodule EngineTest.LoadGreeting do
  @behaviour Ussd.Action

  @impl Ussd.Action
  def execute(context) do
    record = Ussd.Record.new(Ussd.Context.uid(context), Ussd.Context.gid(context))

    if Ussd.Record.has?(record, "name"), do: EngineTest.Greet, else: EngineTest.AskName
  end
end

defmodule EngineTest.Greet do
  use Ussd.State

  transition Ussd.Decisions.Fallback.new(), to: EngineTest.LoadGreeting

  @impl Ussd.State
  def render(context) do
    record = Ussd.Record.new(Ussd.Context.uid(context), Ussd.Context.gid(context))

    Ussd.Menu.build() |> Ussd.Menu.text("Hello #{Ussd.Record.get(record, "name", "stranger")}")
  end
end

defmodule EngineTest.OtherCache do
  @behaviour Ussd.Cache

  alias Ussd.Cache.ETS

  @impl Ussd.Cache
  def get(key, default), do: ETS.get("other:" <> key, default)

  @impl Ussd.Cache
  def set(key, value, ttl), do: ETS.set("other:" <> key, value, ttl)

  @impl Ussd.Cache
  def has?(key), do: ETS.has?("other:" <> key)

  @impl Ussd.Cache
  def increment(key, amount), do: ETS.increment("other:" <> key, amount)

  @impl Ussd.Cache
  def decrement(key, amount), do: ETS.decrement("other:" <> key, amount)

  @impl Ussd.Cache
  def forget(key), do: ETS.forget("other:" <> key)
end

defmodule UssdTest do
  use ExUnit.Case, async: false

  alias Ussd.Context
  alias Ussd.Exceptions.NextStateNotFoundError

  defp dispatch(context, initial, continuing \\ {:start, nil, nil}) do
    {mode, ttl, continuing_state} = continuing

    Ussd.build(context)
    |> Ussd.use_initial_state(initial)
    |> Ussd.use_continuing_state(mode, ttl, continuing_state)
    |> Ussd.use_response(fn _context, message, terminating? -> {message, terminating?} end)
    |> Ussd.run()
  end

  defp unique, do: System.unique_integer([:positive])

  test "renders the initial state on a fresh session" do
    context = Context.new("uid-#{unique()}", "gid-#{unique()}", "")
    {message, terminating?} = dispatch(context, EngineTest.Welcome)

    assert message == "Welcome\n1. Airtime"
    refute terminating?
  end

  test "a matching transition moves to the next state on the next request" do
    uid = "uid-#{unique()}"
    gid = "gid-#{unique()}"

    dispatch(Context.new(uid, gid, ""), EngineTest.Welcome)
    {message, terminating?} = dispatch(Context.new(uid, gid, "1"), EngineTest.Welcome)

    assert message == "Enter amount"
    refute terminating?
  end

  test "back/1 returns to the state that transitioned away, via the session's back-stack" do
    uid = "uid-#{unique()}"
    gid = "gid-#{unique()}"

    dispatch(Context.new(uid, gid, ""), EngineTest.Welcome)
    dispatch(Context.new(uid, gid, "1"), EngineTest.Welcome)
    {message, _} = dispatch(Context.new(uid, gid, "0"), EngineTest.Welcome)

    assert message == "Welcome\n1. Airtime"
  end

  test "terminate/0 marks the response as ending the session" do
    uid = "uid-#{unique()}"
    gid = "gid-#{unique()}"

    dispatch(Context.new(uid, gid, ""), EngineTest.Welcome)
    dispatch(Context.new(uid, gid, "1"), EngineTest.Welcome)
    {message, terminating?} = dispatch(Context.new(uid, gid, "anything"), EngineTest.Welcome)

    assert message == "Thank you"
    assert terminating?
  end

  test "a state with no transition/back/terminate raises NextStateNotFoundError, handled via bail" do
    uid = "uid-#{unique()}"
    gid = "gid-#{unique()}"

    dispatch(Context.new(uid, gid, ""), EngineTest.DeadEnd)

    {message, terminating?} =
      Context.new(uid, gid, "1")
      |> Ussd.build()
      |> Ussd.use_initial_state(EngineTest.DeadEnd)
      |> Ussd.use_exception_handler(fn %NextStateNotFoundError{} -> "custom error" end)
      |> Ussd.use_response(fn _context, message, terminating? -> {message, terminating?} end)
      |> Ussd.run()

    assert message == "custom error"
    assert terminating?
  end

  test "pagination pages a listing forward via next, then falls through once exhausted" do
    uid = "uid-#{unique()}"
    gid = "gid-#{unique()}"

    {page1, _} = dispatch(Context.new(uid, gid, ""), EngineTest.Catalog)
    assert page1 == "1.A\n2.B"

    {page2, _} = dispatch(Context.new(uid, gid, "#"), EngineTest.Catalog)
    assert page2 == "3.C\n4.D"

    {page3, _} = dispatch(Context.new(uid, gid, "#"), EngineTest.Catalog)
    assert page3 == "5.E"

    {after_last, terminating?} = dispatch(Context.new(uid, gid, "#"), EngineTest.Catalog)
    assert after_last == "Detail"
    assert terminating?
  end

  test "truncation shows chunks with a 'more' marker, then falls through once exhausted" do
    uid = "uid-#{unique()}"
    gid = "gid-#{unique()}"

    {chunk1, terminating1?} = dispatch(Context.new(uid, gid, ""), EngineTest.LongText)
    assert chunk1 == "one\nMore"
    refute terminating1?

    {chunk2, _} = dispatch(Context.new(uid, gid, "#"), EngineTest.LongText)
    assert chunk2 == "two\nMore"

    {chunk3, _} = dispatch(Context.new(uid, gid, "#"), EngineTest.LongText)
    assert chunk3 == "three\nMore"

    {chunk4, _} = dispatch(Context.new(uid, gid, "#"), EngineTest.LongText)
    assert chunk4 == "four\nMore"

    {chunk5, terminating5?} = dispatch(Context.new(uid, gid, "#"), EngineTest.LongText)
    assert chunk5 == "five"
    refute terminating5?

    {after_chunks, terminating6?} = dispatch(Context.new(uid, gid, "#"), EngineTest.LongText)
    assert after_chunks == "Done"
    assert terminating6?
  end

  test "an Ussd.Action chain resolves down to a real state before rendering" do
    context = Context.new("uid-#{unique()}", "gid-#{unique()}", "")
    {message, _} = dispatch(context, EngineTest.PassThrough)

    assert message == "Welcome\n1. Airtime"
  end

  test "use_configurator/2 applies shared setup" do
    context = Context.new("uid-#{unique()}", "gid-#{unique()}", "")

    result =
      context
      |> Ussd.build()
      |> Ussd.use_initial_state(EngineTest.Welcome)
      |> Ussd.use_continuing_state(:start)
      |> Ussd.use_configurator(EngineTest.Configurator)
      |> Ussd.run()

    assert {:custom, "Welcome\n1. Airtime", false} = result
  end

  test ":continue mode silently resumes a live session under a fresh session id, same caller" do
    gid = "gid-#{unique()}"
    old_uid = "uid-#{unique()}-old"
    new_uid = "uid-#{unique()}-new"

    dispatch(Context.new(old_uid, gid, ""), EngineTest.Welcome, {:continue, 60, nil})

    {message, terminating?} = dispatch(Context.new(new_uid, gid, ""), EngineTest.Welcome, {:continue, 60, nil})

    assert message == "Welcome\n1. Airtime"
    refute terminating?

    {message, _} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.Welcome, {:continue, 60, nil})
    assert message == "Enter amount"
  end

  test ":continue mode shows the resumed screen again instead of answering it with the redial's input" do
    gid = "gid-#{unique()}"
    old_uid = "uid-#{unique()}-old"
    new_uid = "uid-#{unique()}-new"
    continuing = {:continue, 60, nil}

    dispatch(Context.new(old_uid, gid, ""), EngineTest.Amount, continuing)

    assert {"How much?", false} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.Amount, continuing)
    assert {"Bought 25", true} = dispatch(Context.new(new_uid, gid, "25"), EngineTest.Amount, continuing)
  end

  test ":confirm mode prompts before resuming, and resumes on a matching confirm" do
    gid = "gid-#{unique()}"
    old_uid = "uid-#{unique()}-old"
    new_uid = "uid-#{unique()}-new"
    continuing = {:confirm, 60, EngineTest.ConfirmResume}

    dispatch(Context.new(old_uid, gid, ""), EngineTest.Welcome, continuing)

    {prompt, prompt_terminating?} = dispatch(Context.new(new_uid, gid, ""), EngineTest.Welcome, continuing)
    assert prompt == "Resume?"
    refute prompt_terminating?

    {resumed, _} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.Welcome, continuing)
    assert resumed == "Welcome\n1. Airtime"

    {next, _} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.Welcome, continuing)
    assert next == "Enter amount"
  end

  test ":confirm mode does not use the caller's yes as the answer to the resumed screen" do
    gid = "gid-#{unique()}"
    old_uid = "uid-#{unique()}-old"
    new_uid = "uid-#{unique()}-new"
    continuing = {:confirm, 60, EngineTest.ConfirmResume}

    dispatch(Context.new(old_uid, gid, ""), EngineTest.Amount, continuing)
    dispatch(Context.new(new_uid, gid, ""), EngineTest.Amount, continuing)

    assert {"How much?", false} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.Amount, continuing)
    assert {"Bought 25", true} = dispatch(Context.new(new_uid, gid, "25"), EngineTest.Amount, continuing)
  end

  describe "with a one second session_ttl" do
    setup do
      previous = Application.get_env(:ussd, :session_ttl)
      Application.put_env(:ussd, :session_ttl, 1)

      on_exit(fn ->
        if previous, do: Application.put_env(:ussd, :session_ttl, previous), else: Application.delete_env(:ussd, :session_ttl)
      end)
    end

    test "every answer keeps the session alive, however long ago it started" do
      uid = "uid-#{unique()}"
      gid = "gid-#{unique()}"

      dispatch(Context.new(uid, gid, ""), EngineTest.Slow)
      dispatch(Context.new(uid, gid, "1"), EngineTest.Slow)

      for _ <- 1..3 do
        Process.sleep(400)
        assert {"How much?", false} = dispatch(Context.new(uid, gid, "nope"), EngineTest.Slow)
      end

      assert {"Slow", false} = dispatch(Context.new(uid, gid, "0"), EngineTest.Slow)
    end

    test "a session can be resumed for the whole continuing ttl, even past session_ttl" do
      gid = "gid-#{unique()}"
      old_uid = "uid-#{unique()}"
      continuing = {:continue, 60, nil}

      dispatch(Context.new(old_uid, gid, ""), EngineTest.Welcome, continuing)
      dispatch(Context.new(old_uid, gid, "1"), EngineTest.Welcome, continuing)
      Process.sleep(1_100)

      assert {"Enter amount", _} = dispatch(Context.new("uid-#{unique()}", gid, ""), EngineTest.Welcome, continuing)
    end

    test ":confirm mode starts afresh when the previous session is gone, instead of asking forever" do
      gid = "gid-#{unique()}"
      new_uid = "uid-#{unique()}-new"
      continuing = {:confirm, nil, EngineTest.ConfirmResume}

      dispatch(Context.new("uid-#{unique()}-old", gid, ""), EngineTest.Welcome, continuing)
      Process.sleep(1_100)

      assert {"Resume?", _} = dispatch(Context.new(new_uid, gid, ""), EngineTest.Welcome, continuing)
      assert {"Welcome\n1. Airtime", _} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.Welcome, continuing)
      assert {"Enter amount", _} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.Welcome, continuing)
    end
  end

  test ":confirm mode does not swallow an answer when resuming expired while the question was on screen" do
    gid = "gid-#{unique()}"
    new_uid = "uid-#{unique()}-new"
    continuing = {:confirm, 1, EngineTest.ConfirmResume}

    dispatch(Context.new("uid-#{unique()}-old", gid, ""), EngineTest.Welcome, continuing)
    assert {"Resume?", _} = dispatch(Context.new(new_uid, gid, ""), EngineTest.Welcome, continuing)
    # Every response renews the caller's resumable marker, so expire it directly.
    Ussd.Record.forget(Ussd.Record.new(new_uid, gid), "__spur__", public: true)

    assert {"Welcome\n1. Airtime", _} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.Welcome, continuing)
    assert {"Enter amount", _} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.Welcome, continuing)
  end

  describe "with a gettext backend" do
    setup do
      Application.put_env(:ussd, :gettext_backend, EngineTest.Gettext)
      on_exit(fn -> Application.delete_env(:ussd, :gettext_backend) end)
    end

    test "one caller's language does not carry over to the next request in the same process" do
      uid = "uid-#{unique()}"
      gid = "gid-#{unique()}"
      dispatch(Context.new(uid, gid, ""), EngineTest.ShowsLocale)

      assert {"fr", _} = dispatch(Context.new(uid, gid, "2"), EngineTest.ShowsLocale)
      assert {"en", _} = dispatch(Context.new("uid-#{unique()}", "gid-#{unique()}", ""), EngineTest.ShowsLocale)
      assert {"fr", _} = dispatch(Context.new(uid, gid, "2"), EngineTest.ShowsLocale)
    end

    test "a locale the app set before the request is used, and kept afterwards" do
      Gettext.put_locale(EngineTest.Gettext, "tw")

      assert {"tw", _} = dispatch(Context.new("uid-#{unique()}", "gid-#{unique()}", ""), EngineTest.ShowsLocale)
      assert Gettext.get_locale(EngineTest.Gettext) == "tw"
    end
  end

  test "without an exception handler the caller sees a generic message and the error is logged" do
    log =
      ExUnit.CaptureLog.capture_log(fn ->
        {message, terminating?} = dispatch(Context.new("uid-#{unique()}", "gid-#{unique()}", ""), EngineTest.Raises)

        assert message == "Something went wrong. Please try again."
        assert terminating?
      end)

    assert log =~ "secret database details"
  end

  test ":confirm mode starts a brand-new session on a non-matching confirm" do
    gid = "gid-#{unique()}"
    old_uid = "uid-#{unique()}-old"
    new_uid = "uid-#{unique()}-new"
    continuing = {:confirm, 60, EngineTest.ConfirmResume}

    dispatch(Context.new(old_uid, gid, ""), EngineTest.Welcome, continuing)
    dispatch(Context.new(new_uid, gid, ""), EngineTest.Welcome, continuing)

    {message, _} = dispatch(Context.new(new_uid, gid, "no"), EngineTest.Welcome, continuing)
    assert message == "Welcome\n1. Airtime"
  end

  describe "saved values after a session resumes" do
    setup do
      %{gid: "gid-#{unique()}", old_uid: "uid-#{unique()}-old", new_uid: "uid-#{unique()}-new"}
    end

    test ":continue mode keeps them for screens, callbacks and actions", %{gid: gid, old_uid: old_uid, new_uid: new_uid} do
      continuing = {:continue, 60, nil}

      dispatch(Context.new(old_uid, gid, ""), EngineTest.AskName, continuing)
      dispatch(Context.new(old_uid, gid, "Ama"), EngineTest.AskName, continuing)

      assert {"Hello Ama", false} = dispatch(Context.new(new_uid, gid, ""), EngineTest.AskName, continuing)
      assert {"Hello Ama", false} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.AskName, continuing)
    end

    test ":continue mode keeps them through a second redial", %{gid: gid, old_uid: old_uid, new_uid: new_uid} do
      continuing = {:continue, 60, nil}

      dispatch(Context.new(old_uid, gid, ""), EngineTest.AskName, continuing)
      dispatch(Context.new(new_uid, gid, ""), EngineTest.AskName, continuing)
      dispatch(Context.new(new_uid, gid, "Ama"), EngineTest.AskName, continuing)

      assert {"Hello Ama", false} = dispatch(Context.new("uid-#{unique()}", gid, ""), EngineTest.AskName, continuing)
    end

    test ":confirm mode keeps them when the caller says yes", %{gid: gid, old_uid: old_uid, new_uid: new_uid} do
      continuing = {:confirm, 60, EngineTest.ConfirmResume}

      dispatch(Context.new(old_uid, gid, ""), EngineTest.AskName, continuing)
      dispatch(Context.new(old_uid, gid, "Ama"), EngineTest.AskName, continuing)
      dispatch(Context.new(new_uid, gid, ""), EngineTest.AskName, continuing)

      assert {"Hello Ama", false} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.AskName, continuing)
      assert {"Hello Ama", false} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.AskName, continuing)
    end

    test ":confirm mode leaves them behind when the caller says no", %{gid: gid, old_uid: old_uid, new_uid: new_uid} do
      continuing = {:confirm, 60, EngineTest.ConfirmResume}

      dispatch(Context.new(old_uid, gid, ""), EngineTest.LoadGreeting, continuing)
      dispatch(Context.new(old_uid, gid, "Ama"), EngineTest.LoadGreeting, continuing)
      dispatch(Context.new(new_uid, gid, ""), EngineTest.LoadGreeting, continuing)

      assert {"Your name?", false} = dispatch(Context.new(new_uid, gid, "2"), EngineTest.LoadGreeting, continuing)
    end

    test "a paginated list resumes on the page the caller left", %{gid: gid, old_uid: old_uid, new_uid: new_uid} do
      continuing = {:continue, 60, nil}

      dispatch(Context.new(old_uid, gid, ""), EngineTest.Catalog, continuing)
      {second_page, _} = dispatch(Context.new(old_uid, gid, "#"), EngineTest.Catalog, continuing)

      assert {^second_page, _} = dispatch(Context.new(new_uid, gid, ""), EngineTest.Catalog, continuing)
    end

    test "the gateway and telemetry still get the new session id", %{gid: gid, old_uid: old_uid, new_uid: new_uid} do
      test_process = self()
      handler = "resume-#{unique()}"

      :telemetry.attach(
        handler,
        [:ussd, :state, :entered],
        fn _event, _measurements, metadata, _config -> send(test_process, {:entered, Context.uid(metadata.context)}) end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler) end)

      dispatch(Context.new(old_uid, gid, ""), EngineTest.AskName, {:continue, 60, nil})

      reply =
        Ussd.build(Context.new(new_uid, gid, ""))
        |> Ussd.use_initial_state(EngineTest.AskName)
        |> Ussd.use_continuing_state(:continue, 60)
        |> Ussd.use_response(Ussd.Responses.Nalo)
        |> Ussd.run()

      assert reply["USERID"] == new_uid
      assert_received {:entered, ^new_uid}
    end

    test "Ussd.Test record assertions follow the resumed session" do
      Ussd.Test.build(EngineTest.AskName)
      |> Ussd.Test.use_continuing_state(:continue, 60)
      |> Ussd.Test.start()
      |> Ussd.Test.input("Ama")
      |> Ussd.Test.timeout(0)
      |> Ussd.Test.assert_see("Hello Ama")
      |> Ussd.Test.assert_record_has("name", "Ama")
    end
  end

  test "pagination works with a cache set through use_store/2" do
    uid = "uid-#{unique()}"
    gid = "gid-#{unique()}"

    run = fn input ->
      Ussd.build(Context.new(uid, gid, input))
      |> Ussd.use_initial_state(EngineTest.Catalog)
      |> Ussd.use_store(EngineTest.OtherCache)
      |> Ussd.use_response(fn _context, message, _terminating? -> message end)
      |> Ussd.run()
    end

    first_page = run.("")

    refute run.("#") == first_page
  end
end
