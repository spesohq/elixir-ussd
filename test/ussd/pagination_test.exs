defmodule Ussd.PaginationTest do
  use ExUnit.Case, async: false

  import Ussd.Test

  defmodule Home do
    use Ussd.State, initial: true

    transition Ussd.Decisions.Equal.new("1"), to: Ussd.PaginationTest.Items

    @impl Ussd.State
    def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.text("Home")
  end

  defmodule Items do
    use Ussd.State
    use Ussd.Pagination, per_page: 1

    alias Ussd.Decisions.Equal

    paginate next: Equal.new("#"), previous: Equal.new("*")
    transition Equal.new("9"), to: Ussd.PaginationTest.Home

    @impl Ussd.Pagination
    def get_items(_context), do: Process.get(:items)

    @impl Ussd.State
    def render(context) do
      Ussd.Menu.build()
      |> Ussd.Menu.line("Page #{current_page(context)} of #{last_page(context)}")
      |> Ussd.Menu.listing(get_items(context), page: current_page(context), per_page: 1)
    end
  end

  defp open_last_page(items) do
    Process.put(:items, items)

    Enum.reduce(tl(items), build(Home) |> start() |> input("1"), fn _item, test -> input(test, "#") end)
  end

  test "a list that got shorter shows its last page, not an empty one" do
    test = open_last_page(["A", "B", "C"]) |> assert_see("Page 3 of 3") |> input("9")

    Process.put(:items, ["A", "B"])

    test
    |> input("1")
    |> assert_see("Page 2 of 2\n2.B")
    |> input("*")
    |> assert_see("Page 1 of 2\n1.A")
  end

  test "a list that became empty shows page 1" do
    test = open_last_page(["A", "B"]) |> input("9")

    Process.put(:items, [])

    test |> input("1") |> assert_see("Page 1 of 1")
  end

  test "going back to a list keeps the page" do
    open_last_page(["A", "B", "C"]) |> input("9") |> input("1") |> assert_see("Page 3 of 3")
  end
end
