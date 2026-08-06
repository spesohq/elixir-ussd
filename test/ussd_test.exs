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

defmodule EngineTest.Configurator do
  @behaviour Ussd.Configurator

  @impl Ussd.Configurator
  def configure(ussd), do: Ussd.use_response(ussd, fn _context, message, terminating? -> {:custom, message, terminating?} end)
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

    {message, terminating?} = dispatch(Context.new(new_uid, gid, "1"), EngineTest.Welcome, {:continue, 60, nil})

    assert message == "Enter amount"
    refute terminating?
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
    assert resumed == "Enter amount"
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
end
