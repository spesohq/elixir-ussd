defmodule Ussd.GeneratorsTest do
  use ExUnit.Case, async: false

  import Ussd.Test

  defmodule Home do
    use Ussd.State, initial: true

    transition Ussd.Decisions.Equal.new("1"), to: Ussd.GeneratorsTest.Amount

    @impl Ussd.State
    def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Home")
  end

  defmodule Amount do
    use Ussd.State

    transition Ussd.Decisions.Fallback.new(), to: __MODULE__

    @impl Ussd.State
    def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Enter amount")
  end

  @tag :tmp_dir
  test "a generated --continue state lets the customer resume or start again", %{tmp_dir: tmp_dir} do
    Mix.shell(Mix.Shell.Quiet)
    on_exit(fn -> Mix.shell(Mix.Shell.IO) end)

    [{resume, _}] =
      File.cd!(tmp_dir, fn ->
        Mix.Tasks.Ussd.Gen.State.run(["GeneratedResume", "--continue"])
        [path] = Path.wildcard("lib/**/generated_resume.ex")
        Code.compile_file(path)
      end)

    dropped_call = fn ->
      build(Home)
      |> use_continuing_state(:confirm, 300, resume)
      |> start()
      |> input("1")
      |> timeout(1)
      |> assert_not_terminated()
      |> assert_see("Continue where you stopped?")
    end

    dropped_call.() |> input("1") |> assert_see("Enter amount")
    dropped_call.() |> input("2") |> assert_see("Home")
  end
end
