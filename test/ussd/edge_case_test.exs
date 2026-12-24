defmodule Ussd.LintFixtures.Choose do
  @behaviour Ussd.Action

  @impl Ussd.Action
  def execute(_context), do: Ussd.LintFixtures.Behind
end

defmodule Ussd.LintFixtures.Behind do
  use Ussd.State

  back "0"
  transition Ussd.Decisions.Fallback.new(), to: App.Missing

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build()
end

defmodule Ussd.EdgeCaseTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO
  import Ussd.Test

  alias Ussd.{Cache, Menu, Record}

  defmodule ListDecision do
    defstruct [:options]

    defimpl Ussd.Decision do
      def decide(_decision, _actual), do: false
    end
  end

  defmodule CheckAmount do
    @behaviour Ussd.Action

    @impl Ussd.Action
    def execute(_context), do: Ussd.EdgeCaseTest.Amount
  end

  defmodule Amount do
    use Ussd.State

    back Ussd.Decisions.Equal.new("0")
    transition Ussd.Decisions.Fallback.new(), to: Ussd.EdgeCaseTest.CheckAmount

    @impl Ussd.State
    def render(_context), do: Menu.build() |> Menu.text("Enter amount")
  end

  defmodule LongText do
    use Ussd.State

    alias Ussd.Decisions.{Equal, Fallback}

    truncate limit: 20, ending: "#. More", more: Equal.new("#")
    back Equal.new("0")
    transition Equal.new("9"), to: Ussd.EdgeCaseTest.Amount
    transition Fallback.new(), to: __MODULE__

    @impl Ussd.State
    def render(_context), do: Menu.build() |> Menu.text(Process.get(:text))
  end

  defmodule Items do
    use Ussd.State
    use Ussd.Pagination, per_page: 1

    alias Ussd.Decisions.{Equal, Fallback}

    paginate next: Equal.new("#"), previous: Equal.new("*")
    transition Equal.new("9"), to: Ussd.EdgeCaseTest.Amount
    transition Fallback.new(), to: __MODULE__

    @impl Ussd.Pagination
    def get_items(_context), do: ["A", "B", "C"]

    @impl Ussd.State
    def render(context), do: Menu.build() |> Menu.text("Page #{current_page(context)}")
  end

  defmodule Home do
    use Ussd.State, initial: true

    alias Ussd.Decisions.Equal

    transition Equal.new("1"), to: Ussd.EdgeCaseTest.Amount
    transition Equal.new("2"), to: Ussd.EdgeCaseTest.LongText
    transition Equal.new("3"), to: Ussd.EdgeCaseTest.Items
    transition %Ussd.EdgeCaseTest.ListDecision{options: %{a: 1}}, to: Ussd.EdgeCaseTest.Amount

    @impl Ussd.State
    def render(_context), do: Menu.build() |> Menu.text("Home")
  end

  defmodule Fails do
    use Ussd.State

    @impl Ussd.State
    def render(_context), do: raise("broken")
  end

  defmodule EchoesInput do
    use Ussd.State, initial: true

    @impl Ussd.State
    def render(context) do
      case Ussd.Context.input(context) do
        "" -> Menu.build()
      end
    end
  end

  defmodule BackOnly do
    use Ussd.State

    back Ussd.Decisions.Fallback.new()

    @impl Ussd.State
    def render(_context), do: Menu.build() |> Menu.text("Try again")
  end

  defmodule OpensBackOnly do
    use Ussd.State, initial: true

    transition Ussd.Decisions.Fallback.new(), to: Ussd.EdgeCaseTest.BackOnly

    @impl Ussd.State
    def render(_context), do: Menu.build() |> Menu.text("Question")
  end

  defmodule Resume do
    use Ussd.State, continue: true

    @impl Ussd.ContinueState
    def confirm, do: Ussd.Decisions.Equal.new("1")

    @impl Ussd.State
    def render(_context), do: Menu.build() |> Menu.text("Continue?")
  end

  defmodule BrokenCache do
    def get(_key, _default), do: raise("down")
    def has?(_key), do: raise("down")
    def set(_key, _value, _ttl), do: raise("down")
    def forget(_key), do: raise("down")
  end

  defmodule Setup do
    @behaviour Ussd.Configurator

    @impl Ussd.Configurator
    def configure(ussd), do: Ussd.use_exception_handler(ussd, fn _exception -> "From setup" end)
  end

  @long_text "one one one two two two three three four four five five five"

  setup do
    Process.put(:text, @long_text)
    :ok
  end

  test "back leaves a screen that an action showed again" do
    build(Home) |> start() |> input("1") |> input("wrong") |> assert_see("Enter amount") |> input("0") |> assert_see("Home")
  end

  test "long text starts from the beginning when opened again" do
    build(Home)
    |> start()
    |> input("2")
    |> assert_see("one")
    |> input("#")
    |> assert_see("two")
    |> input("0")
    |> input("2")
    |> assert_see("one")
  end

  test "long text that got shorter shows its last part" do
    test = build(Home) |> start() |> input("2") |> input("#") |> input("#") |> input("#") |> assert_see("four")

    Process.put(:text, "one one one two two two")

    test |> input("x") |> assert_see("two")
  end

  test "back returns to the part the customer left" do
    build(Home)
    |> start()
    |> input("2")
    |> input("#")
    |> assert_see("two")
    |> input("9")
    |> assert_see("Enter amount")
    |> input("0")
    |> assert_see("two")
  end

  test "an input can be nil" do
    assert Ussd.Context.input(Ussd.Context.new("uid", "gid", nil)) == ""
  end

  test "format/3 keeps ~~ and padding" do
    assert Menu.build() |> Menu.format("~~s ~5s|~-5s|~5.3.0s", ["é", "é", "abc"]) |> to_string() == "~s     é|é    |00abc"
  end

  test "a cache that fails does not replace the customer's message" do
    context = Ussd.Context.new("uid", "gid", "")

    result =
      ExUnit.CaptureLog.with_log(fn ->
        Ussd.build(context)
        |> Ussd.use_initial_state(Home)
        |> Ussd.use_continuing_state(:continue, 60)
        |> Ussd.use_store(BrokenCache)
        |> Ussd.use_exception_handler(fn _exception -> "Sorry" end)
        |> Ussd.run()
      end)

    assert {%{message: "Sorry", terminating: true}, _log} = result
  end

  test "truncate counts characters, and leaves text that fits exactly" do
    for text <- [String.duplicate("a", 20), String.duplicate("é", 20)] do
      Process.put(:text, text)
      build(Home) |> start() |> input("2") |> assert_see(text)
    end
  end

  test "each answer extends the page and the language with the rest of the session" do
    Application.put_env(:ussd, :session_ttl, 2)
    on_exit(fn -> Application.delete_env(:ussd, :session_ttl) end)

    test = build(Home) |> start() |> input("3") |> input("#") |> assert_see("Page 2")
    %{uid: uid, gid: gid} = test.actors[test.actor]
    record = Record.new(uid, gid)
    Record.set_locale(record, "fr", ttl: 2)

    test =
      Enum.reduce(1..3, test, fn _count, test ->
        Process.sleep(900)
        input(test, "x")
      end)

    assert_see(test, "Page 2")
    assert Record.locale(record) == "fr"
  end

  test "later screens keep the page of a list" do
    Application.put_env(:ussd, :session_ttl, 2)
    on_exit(fn -> Application.delete_env(:ussd, :session_ttl) end)

    test = build(Home) |> start() |> input("3") |> input("#") |> input("9") |> assert_see("Enter amount")

    test =
      Enum.reduce(1..3, test, fn _count, test ->
        Process.sleep(900)
        input(test, "x")
      end)

    test |> input("0") |> assert_see("Page 2")
  end

  test "the default exception handler does not log what the customer typed" do
    log =
      ExUnit.CaptureLog.capture_log(fn ->
        build(EchoesInput) |> start("7391") |> assert_see("Something went wrong")
      end)

    assert log =~ "no case clause matching"
    assert log =~ "[FILTERED]"
    refute log =~ "7391"
  end

  test "lint only warns about a back-only screen when it comes first" do
    assert {[], [{BackOnly, "Only has back/1" <> _rest}], 1} = Mix.Tasks.Ussd.Lint.check([BackOnly])
    assert {[], [], 2} = Mix.Tasks.Ussd.Lint.check([OpensBackOnly])
  end

  test "lint accepts a resume screen given by name" do
    assert {[], [], 1} = Mix.Tasks.Ussd.Lint.check([Resume])
  end

  test "the simulator shows every key that was pressed" do
    output = capture_io("3\n*\n:exit\n", fn -> Mix.Tasks.Ussd.Simulate.run([inspect(Home)]) end)
    assert output =~ "*3**#"
  end

  test "a counter starts again after it expired" do
    key = "edge:#{System.unique_integer([:positive])}"
    Cache.ETS.set(key, 5, 1)
    Process.sleep(1_050)

    assert Cache.ETS.increment(key) == 1
    assert Cache.ETS.get(key) == 1
  end

  test "format/3 keeps accents in the format and in the values" do
    menu = Menu.build() |> Menu.format("Crédit ɛ: ~s ~ts ~.2f", ["Français", "Eʋe", 1.5])
    assert to_string(menu) == "Crédit ɛ: Français Eʋe 1.50"
  end

  test "the exception handler chosen in a test wins over a configurator" do
    build(Fails)
    |> use_configurator(Setup)
    |> use_exception_handler(fn _exception -> "From test" end)
    |> start()
    |> assert_see("From test")
  end

  test "lint finds broken screens behind an action, and rules without a decision" do
    Application.put_env(:ussd, :namespace, Ussd.LintFixtures)
    on_exit(fn -> Application.delete_env(:ussd, :namespace) end)

    {errors, warnings, 1} = Mix.Tasks.Ussd.Lint.check([Ussd.LintFixtures.Choose])

    assert Enum.any?(errors, fn {module, message} ->
             module == Ussd.LintFixtures.Behind and message =~ "App.Missing does not exist"
           end)

    assert Enum.any?(errors, fn {_module, message} -> message =~ ~s(back/2 decision "0" does not implement) end)
    assert [{Ussd.LintFixtures.Behind, "Not reached" <> _rest}] = warnings
  end

  test "decisions can be described when the order of their fields is unknown" do
    alias Ussd.Decisions.{Between, Equal, Fallback}

    assert Ussd.FlowIntrospection.describe_decision(Between.new(1, 10), [:low, :high]) == "Between(1, 10)"
    assert Ussd.FlowIntrospection.describe_decision(Between.new(1, 10), :unknown) == "Between(high: 10, low: 1)"
    assert Ussd.FlowIntrospection.describe_decision(Equal.new("1"), :unknown) == "Equal('1')"
    assert Ussd.FlowIntrospection.describe_decision(Fallback.new(), :unknown) == "Fallback"
  end

  test "graph describes decisions with any kind of value" do
    output = capture_io(fn -> Mix.Tasks.Ussd.Graph.run([inspect(Home)]) end)
    assert output =~ "ListDecision(%{a: 1})"
  end
end
