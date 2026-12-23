defmodule Ussd.MenuTest.Gettext do
  use Gettext.Backend, otp_app: :ussd

  @impl Gettext.Backend
  def handle_missing_translation(locale, _domain, _context, message, _bindings), do: {:default, "#{locale}: #{message}"}
end

defmodule Ussd.MenuTest do
  use ExUnit.Case, async: false

  alias Ussd.Exceptions.NoGettextBackendConfiguredError
  alias Ussd.Menu

  test "text/2 and line/2 append content" do
    menu =
      Menu.build()
      |> Menu.text("Welcome")
      |> Menu.line(" to Ussd")
      |> Menu.text("Bye")

    assert to_string(menu) == "Welcome to Ussd\nBye"
  end

  test "line_break/2 appends newlines" do
    menu = Menu.build() |> Menu.text("A") |> Menu.line_break(2) |> Menu.text("B")
    assert to_string(menu) == "A\n\nB"
  end

  test "listing/3 numbers items with the default numbering" do
    menu = Menu.build() |> Menu.listing(["Airtime", "Data"])
    assert to_string(menu) == "1.Airtime\n2.Data\n"
  end

  test "listing/3 supports a custom spacer, divider and numbering" do
    menu =
      Menu.build()
      |> Menu.listing(["Airtime", "Data"], spacer: ") ", divider: " | ", numbering: &("#{&1 + 1}"))

    assert to_string(menu) == "1) Airtime | 2) Data | "
  end

  test "listing/3 pages a list with :page and :per_page" do
    menu = Menu.build() |> Menu.listing(["A", "B", "C", "D", "E"], page: 2, per_page: 2)
    assert to_string(menu) == "3.C\n4.D\n"
  end

  test "format/3 renders with :io_lib.format placeholders" do
    menu = Menu.build() |> Menu.format("Balance: ~s", ["GHS 10.00"])
    assert to_string(menu) == "Balance: GHS 10.00"
  end

  test "append/2 and prepend/2 accept another menu or a builder function" do
    base = Menu.build() |> Menu.text("middle")

    appended = Menu.append(base, Menu.build() |> Menu.text("-end"))
    assert to_string(appended) == "middle-end"

    prepended = Menu.prepend(base, fn menu -> Menu.text(menu, "start-") end)
    assert to_string(prepended) == "start-middle"
  end

  test "trans/4 raises without a configured Gettext backend" do
    assert_raise NoGettextBackendConfiguredError, fn ->
      Menu.build() |> Menu.trans("greeting")
    end
  end

  describe "with a gettext backend" do
    setup do
      Application.put_env(:ussd, :gettext_backend, Ussd.MenuTest.Gettext)
      on_exit(fn -> Application.delete_env(:ussd, :gettext_backend) end)
    end

    test "trans/4 uses the given locale, even when the backend has its own" do
      Gettext.put_locale(Ussd.MenuTest.Gettext, "en")

      menu =
        Menu.build()
        |> Menu.trans_line("Hello", %{}, "fr")
        |> Menu.trans("Bye")

      assert to_string(menu) == "fr: Hello\nen: Bye"
      assert Gettext.get_locale(Ussd.MenuTest.Gettext) == "en"
    end
  end
end
