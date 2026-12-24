# Elixir USSD usage rules

- Each USSD screen is a **state** module under `MyApp.Ussd.States`. `render/1` returns a `Ussd.Menu`; macros in the module say where each answer leads.
- Full guide: `GUIDE.md` at https://hexdocs.pm/ussd/guide.html. Read it before using a feature not covered here.
- Building a whole app, or adding payments, SMS, PINs, languages or resuming? Use the `ussd-development` skill first. If it is not installed, read `deps/ussd/usage-rules/skills/ussd-development/SKILL.md`.
- Do not invent prices, limits, PIN rules or supplier APIs. Ask the user, or state the assumption clearly.
- Reply within 8 seconds. Do payments, SMS and other slow calls in a background job, and never in `render/1`.

## Commands

Create modules with the generators, then check your work:

- `mix ussd.gen.state Welcome --initial` creates a first screen. Drop `--initial` for any other screen, or use `--continue` for one that asks to resume.
- `mix ussd.gen.action`, `ussd.gen.decision`, `ussd.gen.response`, `ussd.gen.configurator` and `ussd.gen.exception_handler` create the other modules.
- `mix ussd.lint` finds dead ends and broken transitions. Run it after every change to a flow. If the flow starts with an action, name that action. Lint cannot see where an action leads, so it may warn that those screens are not reached, but it still checks them for errors. Use `--strict` in CI only if no flow passes through an action. Otherwise the "not reached" warnings always make it fail.
- `mix ussd.graph MyApp.Ussd.States.Welcome` prints the flow as a Mermaid diagram.
- Add `:ussd` to `import_deps` in `.formatter.exs`, so `mix format` keeps `transition`, `back` and the others without brackets.
- `mix ussd.simulate` is interactive. Leave it to the user, and use `Ussd.Test` instead.

## States

```elixir
defmodule MyApp.Ussd.States.Welcome do
  use Ussd.State, initial: true

  alias Ussd.Decisions.{Equal, Fallback}

  transition Equal.new("1"), to: MyApp.Ussd.States.Amount
  transition Fallback.new(), to: MyApp.Ussd.States.InvalidAnswer

  @impl Ussd.State
  def render(_context) do
    Ussd.Menu.build()
    |> Ussd.Menu.line("Welcome")
    |> Ussd.Menu.listing(["Buy airtime"], spacer: ". ")
  end
end

defmodule MyApp.Ussd.States.Amount do
  use Ussd.State

  alias Ussd.Decisions.{Between, Equal, Fallback}

  back Equal.new("0")
  transition Between.new(1, 100), to: MyApp.Ussd.States.Done, callback: &__MODULE__.save_amount/1
  transition Fallback.new(), to: MyApp.Ussd.States.InvalidAnswer

  @impl Ussd.State
  def render(_context) do
    Ussd.Menu.build()
    |> Ussd.Menu.line("Enter amount")
    |> Ussd.Menu.text("0. Back")
  end

  def save_amount(context) do
    Ussd.Record.new(Ussd.Context.uid(context), Ussd.Context.gid(context))
    |> Ussd.Record.set("amount", Ussd.Context.input(context), ttl: 3600)
  end
end

defmodule MyApp.Ussd.States.InvalidAnswer do
  use Ussd.State

  back Ussd.Decisions.Fallback.new()

  @impl Ussd.State
  def render(_context) do
    Ussd.Menu.build()
    |> Ussd.Menu.text("That answer is not valid. Type any key to try again.")
  end
end

defmodule MyApp.Ussd.States.Done do
  use Ussd.State

  terminate()

  @impl Ussd.State
  def render(context) do
    record = Ussd.Record.new(Ussd.Context.uid(context), Ussd.Context.gid(context))

    Ussd.Menu.build()
    |> Ussd.Menu.text("You bought GHS #{Ussd.Record.get(record, "amount")} airtime.")
  end
end
```

- Transitions are checked from top to bottom and the first match wins, so put `Fallback` last.
- For wrong answers, use an error screen with `back Fallback.new()`, as above.
- Every screen needs a `transition`, `back` or `terminate`. An answer that matches nothing ends the session with an error.
- Save answers in a transition `callback:`, not in `render/1`. `render/1` can run more than once.
- Write callbacks as `&Module.function/arity`, taking 0 or 1 arguments. An inline `fn` does not compile there.

## Decisions

- All are in `Ussd.Decisions` and built with `new`: `Equal`, `NotEqual`, `Between`, `NotBetween`, `GreaterThan`, `GreaterThanOrEqualTo`, `LessThan`, `LessThanOrEqualTo`, `In`, `NotIn`, `IsNumeric`, `Length`, `Regex`, `Fallback`.
- `In` and `NotIn` take a list: `In.new(["1", "2"])`.
- Number decisions accept decimals. For whole numbers only, use `Ussd.Decisions.Regex.new(~r/^[0-9]+$/)`.
- `Equal` and `In` compare numbers by value, so `Equal.new("0")` also matches `0000`. Where that matters, such as a back key on a PIN screen, use `Ussd.Decisions.Regex.new(~r/^0$/)`.

## Actions

Use an action when code decides the next screen, such as after an HTTP call. `execute/1` returns a state module or another action. An action can also start a flow.

```elixir
defmodule MyApp.Ussd.Actions.LoadAccount do
  @behaviour Ussd.Action

  @impl Ussd.Action
  def execute(context) do
    if String.starts_with?(Ussd.Context.gid(context), "233"),
      do: MyApp.Ussd.States.Amount,
      else: MyApp.Ussd.States.Done
  end
end
```

## Session data

- `Ussd.Context.uid/1` is the session ID, `gid/1` is the phone number and `input/1` is the latest answer.
- `Ussd.Record` values belong to one session. Pass `public: true` when saving and reading to keep a value under the phone number, across sessions.
- Always pass a `ttl:` in seconds when saving. Without one, the value never expires. Each answer keeps the session open, but does not extend values you saved. Use an hour (`3600`), so an answer cannot expire in the middle of a call.
- Save PINs and other private values with `set_encrypted/4`, and read them with `get_encrypted/4`. Both need `config :ussd, :encryption_key`.
- The default cache keeps sessions in memory on one node. With more than one, write a shared `Ussd.Cache` module and set `config :ussd, :cache`.

## Long content

- For lists, add `use Ussd.Pagination, per_page: 5` and `paginate next: ..., previous: ...`. Return the whole list from `get_items/1`, then pass `page: current_page(context), per_page: 5` to `Ussd.Menu.listing/3`.
- For long text, use `truncate limit: 160, ending: "#. More", more: Equal.new("#")`. A line that fits in one part is never cut.
- `ending` is fixed text that cannot be translated. In an app with more than one language, use one without words, such as `"#. >>"`.
- `back` and `transition` work on every part, so a customer can choose an option before seeing it. Put a menu that costs money on its own screen, after the text.

## Handling the request

```elixir
Ussd.Context.new(session_id, phone_number, input || "")
|> Ussd.build()
|> Ussd.use_initial_state(MyApp.Ussd.States.Welcome)
|> Ussd.use_response(Ussd.Responses.Speso)
|> Ussd.use_exception_handler(fn _exception -> "Sorry, something went wrong. Please try again." end)
|> Ussd.run()
```

- `Ussd.Context.new/3` takes strings. Input is an empty string on the first request.
- Without an exception handler, the error is logged and the customer sees a generic message. With your own handler, log the error yourself, but leave out what the customer typed: it may be a PIN.
- Match the response module to the provider: `Speso`, `AfricasTalking`, `Arkesel`, `Moolre`, `Nalo` or `Nsano`, all in `Ussd.Responses`.
- `Ussd.use_continuing_state/4` lets a customer resume after a dropped call.

## Testing

Write a test for each path through a flow:

```elixir
import Ussd.Test

build(MyApp.Ussd.States.Welcome)
|> start()
|> assert_see("Welcome")
|> input("1")
|> assert_see("Enter amount")
|> input("10")
|> assert_record_has("amount", "10")
|> assert_see("You bought GHS 10 airtime.")
|> assert_terminated()
```
