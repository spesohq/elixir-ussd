# Elixir USSD Toolkit

[![Hex.pm version](https://img.shields.io/hexpm/v/ussd)](https://hex.pm/packages/ussd) [![Hex.pm downloads](https://img.shields.io/hexpm/dt/ussd)](https://hex.pm/packages/ussd)

Build USSD apps in Elixir. Each screen is a small module, and the toolkit remembers where
every customer is.

It works with Phoenix, with Plug, or with plain Elixir. New to USSD? Read
[how USSD works](https://docs.speso.co/ussd) first.

## Install

Add `ussd` to the dependencies in `mix.exs`, then run `mix deps.get`. You need Elixir 1.13
or newer.

```elixir
def deps do
  [
    {:ussd, "~> 0.3.3"}
  ]
end
```

## What a screen looks like

A screen is called a **state**. It says what to show, and where each answer leads.

`Equal.new("1")` matches when the customer types `1`. `Fallback.new()` matches anything
else, and here it shows the same menu again.

```elixir
defmodule MyApp.Ussd.States.Welcome do
  use Ussd.State, initial: true

  alias Ussd.Decisions.{Equal, Fallback}

  transition Equal.new("1"), to: MyApp.Ussd.States.Airtime
  transition Fallback.new(), to: __MODULE__

  @impl Ussd.State
  def render(_context) do
    Ussd.Menu.build()
    |> Ussd.Menu.line("Welcome to MyApp")
    |> Ussd.Menu.text("1. Buy airtime")
  end
end
```

`mix ussd.gen.state Welcome` creates a new screen for you.

## Answer a request

Your USSD provider sends a request each time a customer dials or answers. Pass the session
ID, the phone number and the answer to `Ussd.Context.new/3`, and the toolkit replies with
the next screen.

```elixir
defmodule MyAppWeb.UssdController do
  use MyAppWeb, :controller

  def create(conn, params) do
    reply =
      Ussd.Context.new(params["session_id"], params["msisdn"], params["input"])
      |> Ussd.build()
      |> Ussd.use_initial_state(MyApp.Ussd.States.Welcome)
      |> Ussd.use_response(Ussd.Responses.Speso)
      |> Ussd.run()

    json(conn, reply)
  end
end
```

`Ussd.Responses.Speso` formats the reply for Speso. The toolkit also has replies for
Africa's Talking, Nsano, Nalo, Moolre and Arkesel.

## Try it without a phone

Run the app in your terminal. Type an answer and press Enter. Type `:exit` to stop.

```bash
mix ussd.simulate MyApp.Ussd.States.Welcome
```

## What else it does

- **Go back** to the screen the customer came from, with `back`.
- **Decide in code** where an answer leads, for example after an HTTP call, with
  `Ussd.Action`.
- **Save answers** for the rest of the session with `Ussd.Record`, and encrypt the
  sensitive ones, like PINs.
- **Split long lists** into pages, and cut text that is too long for the screen.
- **Resume a session** when a customer redials after a timeout.
- **Show menus in the customer's language**, using Gettext.
- **Show a friendly message** when your code fails, instead of ending the session.
- **Test whole conversations** with `Ussd.Test`.
- **Check your app** for dead ends and broken links with `mix ussd.lint`, and draw it as a
  diagram with `mix ussd.graph`.

## Documentation

| Goal | Page |
| --- | --- |
| Build and try your first app | [Your first app](https://docs.speso.co/elixir-ussd/first-app) |
| Put it on a real short code | [Connect to Speso](https://docs.speso.co/elixir-ussd/connect-to-speso) |
| Choose the next screen | [Moving between screens](https://docs.speso.co/elixir-ussd/moving-between-screens) |
| Remember what the customer typed | [Saving answers](https://docs.speso.co/elixir-ussd/saving-answers) |
| Use another USSD provider | [Other USSD providers](https://docs.speso.co/elixir-ussd/other-providers) |
| Test your app | [Testing and tools](https://docs.speso.co/elixir-ussd/testing-and-tools) |

The [guide](GUIDE.md) covers every feature in depth, and the full module reference is on
[HexDocs](https://hexdocs.pm/ussd).

## Change log

See the [changelog](CHANGELOG.md) for what has changed recently.

## Security

If you find a security problem, email services@speso.co instead of opening an issue.

## License

MIT. See the [license file](LICENSE) for more information.
