# Guide

The [README](README.md) shows how to install the toolkit and build one screen. This guide
explains every feature, one at a time. For step-by-step pages, see the
[docs](https://docs.speso.co/elixir-ussd).

- [Getting Started](#getting-started)
- [Context](#context)
- [Record](#record)
- [Menu](#menu)
- [Decisions](#decisions)
- [States & Transitions](#states--transitions)
- [Pagination & Truncation](#pagination--truncation)
- [Actions & Conditional Branching](#actions--conditional-branching)
- [Back Navigation](#back-navigation)
- [Resuming Sessions](#resuming-sessions)
- [Configurators](#configurators)
- [Localized Menus](#localized-menus)
- [Encrypted Records](#encrypted-records)
- [Exception Handling](#exception-handling)
- [Gateway Responses](#gateway-responses)
- [Visualizing a Flow](#visualizing-a-flow)
- [Simulating a Session](#simulating-a-session)
- [Linting a Flow](#linting-a-flow)
- [Generators](#generators)
- [Testing](#testing)
- [Session Events](#session-events)
- [Cache Backends](#cache-backends)
- [Configuration Reference](#configuration-reference)

## Getting Started

Each time a customer dials or answers, your USSD provider sends a request. Turn it into a
`Ussd.Context`, then pass it through the builder and finish with `Ussd.run/1`:

```elixir
alias Ussd.Context

context = Context.new(session_id, phone_number, input)

Ussd.build(context)
|> Ussd.use_initial_state(MyApp.Ussd.States.Welcome)
|> Ussd.use_response(Ussd.Responses.Speso)
|> Ussd.run()
```

`Context.new/3` takes three strings:

| Argument | What it is |
| --- | --- |
| `uid` | The session ID. It changes each time the customer dials. |
| `gid` | The phone number. It stays the same when the customer dials again. |
| `input` | What the customer just typed. It is an empty string on the first request. |

`Ussd.run/1` finds the customer's session, or starts a new one, and works out the next
screen. It returns whatever your response formatter makes from that screen: a string, a
map, or anything your provider expects.

## Context

Every screen and action receives the context. You can read it, but not change it.

```elixir
Ussd.Context.uid(context)     #=> "session-abc123"
Ussd.Context.gid(context)     #=> "233200000000"
Ussd.Context.input(context)   #=> "1"
```

To pass extra values to your screens, such as the customer's network, add them with
`with_bag/2`. Read them back with `get/2`:

```elixir
context =
  Context.new(session_id, phone, input)
  |> Context.with_bag(%{network: params["network"]})

Ussd.Context.get(context, :network) #=> "MTN"
```

`with_bag/2` replaces the bag. It does not add to it. Set every value in one call, before
you pass the context to `Ussd.build/1`.

## Record

Each request only carries the latest answer. Use `Ussd.Record` to save answers until you
need them. A record belongs to one session, and it is stored in a `Ussd.Cache` (see
[Cache Backends](#cache-backends)).

```elixir
def render(context) do
  record = Ussd.Record.new(Ussd.Context.uid(context), Ussd.Context.gid(context))

  Ussd.Record.set(record, "selected_plan", "unlimited")
  Ussd.Record.get(record, "selected_plan")       #=> "unlimited"
  Ussd.Record.get(record, "missing_key", "none") #=> "none"
end
```

Every function that reads or saves takes these options:

| Option | What it does |
| --- | --- |
| `:ttl` | The number of seconds to keep the value. Without it, the value never expires. |
| `:public` | Saves the value under the phone number instead of the session ID. It is still there when the customer dials again. Default: `false`. |

`public: true` is also how [Resuming Sessions](#resuming-sessions) moves a session from
the old session ID to the new one.

| Function | What it does |
| --- | --- |
| `set/4` | Saves a value. |
| `get/4` | Reads a value. |
| `set_many/3` | Saves several values. |
| `get_many/4` | Reads several values, in order. |
| `has?/3` | Says whether a value exists. |
| `increment/4` | Adds 1 and returns the new number. |
| `decrement/4` | Takes away 1 and returns the new number. |
| `forget/3` | Deletes a value. |
| `forget_many/3` | Deletes several values. |
| `locale/1`, `set_locale/3` | Reads or saves the session's language. |
| `set_encrypted/4`, `get_encrypted/4` | Saves or reads an encrypted value. See [Encrypted Records](#encrypted-records). |

```elixir
Ussd.Record.increment(record, "otp_attempts")        #=> 1
Ussd.Record.increment(record, "otp_attempts")        #=> 2
Ussd.Record.set_many(record, %{"a" => 1, "b" => 2})
Ussd.Record.get_many(record, ["a", "b", "c"])        #=> [1, 2, nil]
```

## Menu

Every `render/1` returns a `Ussd.Menu`. Start one with `build/0` and add to it with the
pipe operator:

```elixir
@impl Ussd.State
def render(_context) do
  Ussd.Menu.build()
  |> Ussd.Menu.line("Welcome to Speso Bank")
  |> Ussd.Menu.line("Select an option")
  |> Ussd.Menu.listing(["Check Balance", "Transfer", "Buy Airtime"])
  |> Ussd.Menu.line_break()
  |> Ussd.Menu.text("Powered by Speso")
end
```

| Function | What it does |
| --- | --- |
| `text/2` | Adds text, with no new line after it. |
| `line/2` | Adds text, then a new line. |
| `line_break/2` | Adds blank lines. The default is 1. |
| `listing/3` | Adds a numbered list. See below. |
| `format/3` | Adds text formatted with `:io_lib.format/2`, for example `format(menu, "Balance: ~s", ["GHS 10"])`. |
| `append/2`, `prepend/2` | Adds another menu, or the menu a `(menu -> menu)` function builds. |
| `trans/4`, `trans_line/4` | Adds translated text. See [Localized Menus](#localized-menus). |

`listing/3` takes these options:

```elixir
Ussd.Menu.build()
|> Ussd.Menu.listing(
  ["Airtime", "Data Bundle"],
  numbering: &(&1 + 1),  # turns the position into a label; starts at 1
  spacer: ". ",          # between the number and the item; default "."
  divider: "\n",         # between items; default "\n"
  page: 1,               # show only one page of the list
  per_page: 5
)
```

To get the text of a menu, use `to_string(menu)` or put it in a string. This helps when a
`truncate/2` decision needs to measure it.

## Decisions

A decision looks at what the customer typed and says yes or no. You use decisions in
`transition/2`, `back/2`, `paginate/2`, `truncate/2` and `c:Ussd.ContinueState.confirm/0`.

| Decision | Matches when the answer... |
| --- | --- |
| `Ussd.Decisions.Equal.new(x)` | equals `x`. `"7"` matches `7`. |
| `Ussd.Decisions.NotEqual.new(x)` | does not equal `x`. |
| `Ussd.Decisions.Between.new(low, high)` | is a number from `low` to `high`, including both. |
| `Ussd.Decisions.NotBetween.new(low, high)` | is anything `Between` does not match. |
| `Ussd.Decisions.GreaterThan.new(x)` | is more than `x`. |
| `Ussd.Decisions.GreaterThanOrEqualTo.new(x)` | is `x` or more. |
| `Ussd.Decisions.LessThan.new(x)` | is less than `x`. |
| `Ussd.Decisions.LessThanOrEqualTo.new(x)` | is `x` or less. |
| `Ussd.Decisions.In.new([a, b, ...])` | equals one of the list. |
| `Ussd.Decisions.NotIn.new([a, b, ...])` | equals none of the list. |
| `Ussd.Decisions.IsNumeric.new()` | is a whole number or a decimal. |
| `Ussd.Decisions.Length.new(n)` | is exactly `n` characters long. |
| `Ussd.Decisions.Regex.new(~r/.../)` | matches the regular expression. |
| `Ussd.Decisions.Fallback.new()` | is anything. Put it last, to catch every other answer. |

When both sides look like numbers, the comparison decisions compare them as numbers.
Otherwise they compare them as text. So `Between.new(1, 10)` matches `"9"` and `"10"`.

When you give a range or size decision a number, an answer that is not a number never
matches. That includes `"1#"` and an empty answer. Decimals such as `"1.5"` do match.

To write your own decision, make a struct and implement `Ussd.Decision` for it:

```elixir
defmodule MyApp.Decisions.EvenLength do
  defstruct []

  def new, do: %__MODULE__{}

  defimpl Ussd.Decision do
    def decide(_decision, actual), do: rem(String.length(actual), 2) == 0
  end
end
```

`mix ussd.gen.decision EvenLength` creates one for you.

## States & Transitions

A screen is called a **state**. It says what to show, in `render/1`, and where each answer
leads:

```elixir
defmodule MyApp.Ussd.States.Welcome do
  use Ussd.State, initial: true

  alias Ussd.Decisions.{Equal, Fallback}

  transition Equal.new("1"), to: MyApp.Ussd.States.Airtime
  transition Equal.new("2"), to: MyApp.Ussd.States.DataBundle
  transition Fallback.new(), to: __MODULE__

  @impl Ussd.State
  def render(_context) do
    Ussd.Menu.build()
    |> Ussd.Menu.line("Welcome")
    |> Ussd.Menu.listing(["Airtime", "Data Bundle"])
  end
end
```

| Macro | What it does |
| --- | --- |
| `transition` | Moves to another screen when the answer matches. |
| `back` | Returns to the previous screen. See [Back Navigation](#back-navigation). |
| `paginate` | Moves between pages of a list. See [Pagination & Truncation](#pagination--truncation). |
| `truncate` | Splits long text into parts. See [Pagination & Truncation](#pagination--truncation). |
| `terminate` | Marks the last screen. The session ends after it is shown. |

The toolkit checks each `transition` in order and uses the first one that matches. Put
`Fallback` last.

A transition can also run a `callback:`, a function that takes 0 or 1 arguments. It runs
when the answer matches, before the next screen opens, so it is a good place to save the
answer. Write it as `&Module.function/arity`. An inline `fn` does not compile here.

```elixir
transition Equal.new("2"), to: MyApp.Ussd.States.DataBundle, callback: &MyApp.Analytics.selected_data/1
```

`initial: true` marks the first screen of a flow. `mix ussd.lint` uses it to find your
flows. `Ussd.use_initial_state/2` does not check it, so any state or action works there.

If an answer matches nothing, the toolkit raises `Ussd.Exceptions.NextStateNotFoundError`.
Run `mix ussd.lint` to find these screens before your customers do. See
[Linting a Flow](#linting-a-flow).

## Pagination & Truncation

### Split a list into pages

Add `use Ussd.Pagination` to the screen and say how many items fit on a page. Return the
whole list from `get_items/1`. The toolkit keeps track of the page.

```elixir
defmodule MyApp.Ussd.States.Products do
  use Ussd.State
  use Ussd.Pagination, per_page: 5

  alias Ussd.Decisions.{Equal, Fallback}

  paginate next: Equal.new("#"), previous: Equal.new("0")
  transition Fallback.new(), to: MyApp.Ussd.States.ProductDetail

  @impl Ussd.Pagination
  def get_items(_context), do: Catalog.list_products()

  @impl Ussd.State
  def render(context) do
    menu =
      Ussd.Menu.build()
      |> Ussd.Menu.listing(get_items(context), page: current_page(context), per_page: 5)

    if has_next_page?(context), do: Ussd.Menu.text(menu, "#. More"), else: menu
  end
end
```

You can use these in `render/1`: `current_page/1`, `last_page/1`, `first_page?/1`,
`last_page?/1`, `has_next_page?/1` and `has_previous_page?/1`. Each takes the context.

You must write `get_items/1`. Set the page size with the `per_page:` option, or write
`per_page/1` yourself if it changes from customer to customer.

On the last page, `next` no longer matches. On the first page, `previous` no longer
matches. The answer then goes to your other transitions, so a `Fallback` after `paginate`
catches it.

### Split long text into parts

Use `truncate` when the text may be too long for one screen. Some providers limit how many
characters a screen can have. The customer types the `more` key to read the next part.

```elixir
truncate limit: 160, ending: "0. More", more: Equal.new("0")
```

| Option | What it is |
| --- | --- |
| `limit` | The most characters to show at once, including the ending. |
| `ending` | The last line, which tells the customer how to read more. |
| `more` | The answer that opens the next part. |

A line that fits in one part is never cut, so the options of a menu stay whole. `ending` cannot
be translated, so use one without words, such as `#. >>`, if your app has several languages.

Any answer other than `more` goes to `transition` and `back` as usual, on every part. After the last
part, `more` does too. A customer who opens the screen again starts at the first part. One
who comes back to it with `back` sees the part they left.

## Actions & Conditional Branching

Sometimes you only know the next screen after running some code, such as an HTTP call or a
database lookup. Use a `Ussd.Action`. It shows nothing to the customer. It returns the next
screen.

```elixir
defmodule MyApp.Ussd.Actions.LoadAccount do
  @behaviour Ussd.Action

  @impl Ussd.Action
  def execute(context) do
    case Accounts.find(Ussd.Context.get(context, :phone)) do
      {:ok, _account} -> MyApp.Ussd.States.Dashboard
      :error -> MyApp.Ussd.States.Registration
    end
  end
end
```

Use an action anywhere you would use a state: in a `transition` or in
`Ussd.use_initial_state/2`. An action can return another action. The toolkit keeps going
until it reaches a state to show.

## Back Navigation

`back/2` returns the customer to the screen they came from. The toolkit remembers the path
for you.

```elixir
defmodule MyApp.Ussd.States.Airtime do
  use Ussd.State

  alias Ussd.Decisions.{Equal, Fallback}

  back Equal.new("0")
  transition Fallback.new(), to: MyApp.Ussd.States.Confirm

  @impl Ussd.State
  def render(_context), do: Ussd.Menu.build() |> Ussd.Menu.line("Enter amount") |> Ussd.Menu.line("0. Back")
end
```

Each time a `transition` moves to a different screen, the toolkit remembers the screen the
customer left. `back` returns to the last one it remembered. On the first screen there is
nothing to go back to, so `back` does not match and the answer goes to your transitions.

## Resuming Sessions

A call can drop before the customer finishes. By default, dialing again starts a new
session. `Ussd.use_continuing_state/4` lets the customer pick up where they stopped
instead.

| Mode | What happens when the customer dials again |
| --- | --- |
| `:start` | A new session starts. This is the default. |
| `:continue` | The old session carries on, without asking. |
| `:confirm` | A screen asks whether to carry on. |

The number after the mode is how many seconds the old session can be resumed for.

```elixir
Ussd.build(context)
|> Ussd.use_continuing_state(:continue, 300)
|> Ussd.use_initial_state(MyApp.Ussd.States.Welcome)
|> Ussd.run()
```

For `:confirm`, write a screen with `use Ussd.State, continue: true` and a `confirm/0`
callback. `confirm/0` returns the decision that means yes:

```elixir
defmodule MyApp.Ussd.States.ConfirmResume do
  use Ussd.State, continue: true

  @impl Ussd.ContinueState
  def confirm, do: Ussd.Decisions.Equal.new("1")

  @impl Ussd.State
  def render(_context) do
    Ussd.Menu.build() |> Ussd.Menu.line("Resume your previous session?") |> Ussd.Menu.line("1. Yes")
  end
end
```

```elixir
Ussd.build(context)
|> Ussd.use_continuing_state(:confirm, 300, MyApp.Ussd.States.ConfirmResume)
|> Ussd.use_initial_state(MyApp.Ussd.States.Welcome)
|> Ussd.run()
```

If the customer answers yes, the old session carries on. Any other answer starts a new
session at the first screen.

When a session resumes, the customer sees the last screen again, and the toolkit waits for
a new answer. It never uses the redial, or the customer's "yes", as the answer to that
screen. If the old session has already expired, the customer starts again.

Answers saved with `Ussd.Record` are still there after resuming. In your screens, actions
and callbacks, `Ussd.Context.uid/1` returns the ID the session started with. Your response
module gets the new session ID, because that is the one your provider expects.

Both modes use `public: true` (see [Record](#record)) to move the session from the old
session ID to the new one, through the phone number.

## Configurators

If several endpoints share the same setup, put it in a configurator:

```elixir
defmodule MyApp.UssdConfigurator do
  @behaviour Ussd.Configurator

  @impl Ussd.Configurator
  def configure(ussd) do
    ussd
    |> Ussd.use_response(Ussd.Responses.Speso)
    |> Ussd.use_exception_handler(MyApp.UssdErrors)
  end
end
```

```elixir
Ussd.build(context)
|> Ussd.use_configurator(MyApp.UssdConfigurator)
|> Ussd.use_initial_state(MyApp.Ussd.States.Welcome)
|> Ussd.run()
```

## Localized Menus

`Menu.trans/4` and `trans_line/4` translate text with Gettext. Add Gettext and tell the
toolkit which backend to use:

```elixir
# mix.exs
{:gettext, "~> 1.0"}

# config/config.exs
config :ussd, :gettext_backend, MyApp.Gettext
```

```elixir
Ussd.Menu.build() |> Ussd.Menu.trans_line("greeting", %{name: caller_name})
```

Save the customer's language with `Ussd.Record.set_locale/3`. The toolkit uses it on every
later request in that session, so a customer who picks French once sees French until the
session ends.

## Encrypted Records

Encrypt PINs, account numbers and other private values. First set a key:

```elixir
# config/runtime.exs
config :ussd, :encryption_key, System.fetch_env!("USSD_ENCRYPTION_KEY")
```

Then use the encrypted functions for both saving and reading:

```elixir
Ussd.Record.set_encrypted(record, "pin", "1234")
Ussd.Record.get_encrypted(record, "pin") #=> "1234"
Ussd.Record.get(record, "pin")           #=> the encrypted value, not "1234"
```

The toolkit uses AES-256-GCM. It hashes your key to 256 bits, so the key can be any length.

## Exception Handling

If your code raises during `Ussd.run/1`, the request does not crash. The toolkit catches
the error and shows the customer a message. Set that message with
`Ussd.use_exception_handler/2`:

```elixir
defmodule MyApp.UssdErrors do
  @behaviour Ussd.ExceptionHandler

  @impl Ussd.ExceptionHandler
  def handle(_exception), do: "Sorry, something went wrong. Please try again."
end
```

```elixir
Ussd.build(context)
|> Ussd.use_exception_handler(MyApp.UssdErrors)
|> Ussd.run()
```

You can also pass a function:
`Ussd.use_exception_handler(fn _exception -> "Please try again later." end)`.

Without a handler, the toolkit logs the error and the customer sees "Something went wrong.
Please try again." What the customer just typed is left out of the log. With your own handler,
you decide what to log. Error messages can include the customer's answer, such as a PIN.

The session always ends after an error, because there is no screen left to carry on from.

## Gateway Responses

Each USSD provider expects the reply in its own shape. `Ussd.use_response/2` turns the
screen into that shape. The toolkit has six:

| Module | Shape |
| --- | --- |
| `Ussd.Responses.Speso` | `%{"message" => ..., "action" => "prompt" \| "end"}` |
| `Ussd.Responses.AfricasTalking` | `"CON message"` or `"END message"` |
| `Ussd.Responses.Nalo` | `%{"USERID" => uid, "MSISDN" => gid, "USERDATA" => input, "MSG" => ..., "MSGTYPE" => bool}` |
| `Ussd.Responses.Nsano` | `%{"USSDResp" => %{"action" => ..., "menus" => "", "title" => ...}}` |
| `Ussd.Responses.Moolre` | `%{"message" => ..., "reply" => bool}` |
| `Ussd.Responses.Arkesel` | `%{"sessionID" => ..., "userID" => ..., "msisdn" => ..., "message" => ..., "continueSession" => bool}` |

```elixir
Ussd.build(context)
|> Ussd.use_initial_state(MyApp.Ussd.States.Welcome)
|> Ussd.use_response(Ussd.Responses.AfricasTalking)
|> Ussd.run()
```

For another provider, write a module that implements `Ussd.Response`, or pass a function
that takes the context, the message and whether the session ends:
`(context, message, terminating? -> term)`. This command creates a module for you:

```bash
mix ussd.gen.response MyGateway
```

## Visualizing a Flow

`mix ussd.graph` prints your app as a [Mermaid](https://mermaid.js.org) diagram, which
GitHub and many other tools can display.

```bash
mix ussd.graph MyApp.Ussd.States.Welcome
mix ussd.graph MyApp.Ussd.States.Welcome --output flow.mmd
```

It follows every `transition` from the screen you name. Screens you only reach with `back`
appear as one "Previous state" box. Actions appear, but the diagram does not follow them,
because their next screen is only known when the code runs.

## Simulating a Session

Try your app in the terminal, like a real phone. You do not need a provider or a phone.

```bash
mix ussd.simulate MyApp.Ussd.States.Welcome
mix ussd.simulate MyApp.Ussd.States.Welcome --phone 233200000000 --response Ussd.Responses.AfricasTalking
```

| Option | What it does |
| --- | --- |
| `--phone NUMBER` | The phone number to dial from. Without it, the toolkit picks a random one. |
| `--response MODULE` | Also shows what this response formatter would send to the provider. |
| `--with KEY=VALUE` | Adds a value to the context bag. You can repeat it. |
| `--configurator MODULE` | Uses a configurator. You can repeat it. |
| `--continuing-mode start\|continue\|confirm` | How a redial behaves. See [Resuming Sessions](#resuming-sessions). |
| `--continuing-state MODULE` | The screen that asks whether to carry on. |
| `--continuing-ttl SECONDS` | How long a session can be resumed for. |
| `--store MODULE` | The cache to use. |

Type `:restart` to drop the call without ending the session. Type `:exit` to hang up.

## Linting a Flow

`mix ussd.lint` checks all your screens, starting from each one marked `initial: true`. To
check one flow, name its first screen.

```bash
mix ussd.lint
mix ussd.lint MyApp.Ussd.States.Welcome
mix ussd.lint --strict
```

It reports **errors**:

- A `transition` leads to a module that does not exist, or that is not a state or an
  action.
- The decision in a `transition`, `back`, `paginate` or `truncate` is not a
  `Ussd.Decision`, for example `back "0"` instead of `back Equal.new("0")`.
- A screen has no `transition`, `back` or `terminate`. Any answer on it would raise
  `NextStateNotFoundError`.

And **warnings**:

- The first screen only has `back`, so it has nothing to go back to.
- Two transitions match the same answer, so the second one can never run.
- A screen exists, but no flow reaches it.

The check cannot see where an action leads, so it may warn about screens that only an
action opens. Those screens are still checked for errors. If a flow starts with an action,
name it: `mix ussd.lint MyApp.Ussd.Actions.LoadAccount`.

With `--strict`, warnings also make the command fail. Use it in CI if none of your flows pass
through an action.

## Generators

| Command | What it creates |
| --- | --- |
| `mix ussd.gen.state Welcome` | A screen |
| `mix ussd.gen.state Welcome --initial` | The first screen of a flow |
| `mix ussd.gen.state Confirm --continue` | A screen that asks to resume |
| `mix ussd.gen.action LoadAccount` | An action |
| `mix ussd.gen.response MyGateway` | A response formatter |
| `mix ussd.gen.decision EvenLength` | Your own decision |
| `mix ussd.gen.configurator Default` | A configurator |
| `mix ussd.gen.exception_handler Default` | An exception handler |

Each command creates a file at `lib/<namespace>/<kind>/<name>.ex`. The namespace is
`<YourApp>.Ussd` unless you set `config :ussd, :namespace`.

## Testing

`Ussd.Test` lets you walk through a conversation in an ExUnit test, one screen at a time:

```elixir
import Ussd.Test

test "buying airtime" do
  build(MyApp.Ussd.States.Welcome)
  |> start()
  |> assert_see("Welcome")
  |> input("1")
  |> assert_see("Enter amount")
  |> input("5")
  |> assert_terminated()
end
```

| Function | What it checks or does |
| --- | --- |
| `assert_see/2` | The screen shows this text. |
| `assert_terminated/1` | The session has ended. |
| `assert_not_terminated/1` | The session is still going. |
| `assert_context_has/3` | The context has this value. |
| `assert_context_missing/2` | The context does not have this value. |
| `assert_record_has/3` | The record has this value. |
| `assert_record_missing/2` | The record does not have this value. |
| `acting_as/2` | Switches to another customer. |
| `timeout/3` | Waits, then dials again, to test resuming. |

The `/3` assertions take an expected value, or a function that returns true or false.

Each customer in `acting_as/2` has their own session and remembers their own screen. You
can switch between customers without losing either one's place.

`timeout/3` really waits, so you can test what happens when a `:continue` or `:confirm`
session expires.

## Session Events

The toolkit sends two `:telemetry` events during `Ussd.run/1`. Use them for logging or
analytics.

```elixir
:telemetry.attach("log-ussd-states", [:ussd, :state, :entered], fn _event, _measurements, %{state: state, context: context}, _config ->
  Logger.info("#{Ussd.Context.uid(context)} entered #{inspect(state)}")
end, nil)
```

| Event | When it fires | Metadata |
| --- | --- | --- |
| `[:ussd, :state, :entered]` | Just before a screen is shown | `%{state: module, context: Ussd.Context.t()}` |
| `[:ussd, :session, :terminated]` | When the session ends | `%{context: Ussd.Context.t()}` |

## Cache Backends

`Ussd.Record` saves values through a `Ussd.Cache`. The default, `Ussd.Cache.ETS`, keeps
them in memory on one server. Values expire on time: the cache checks when you read a
value, and also clears old values on a schedule.

If your app runs on more than one server, use a shared cache, such as Redis, `:cachex`
with a distributed adapter, or Mnesia. Implement the six `Ussd.Cache` callbacks and point
the toolkit at your module:

```elixir
# config/config.exs
config :ussd, :cache, MyApp.RedisCache
```

Or set it for one request:

```elixir
Ussd.build(context) |> Ussd.use_store(MyApp.RedisCache) |> ...
```

## Configuration Reference

```elixir
config :ussd,
  namespace: "MyApp.Ussd",                                  # used by mix ussd.gen.* and mix ussd.lint
  cache: Ussd.Cache.ETS,                                    # or your own Ussd.Cache module
  cache_sweep_interval: :timer.minutes(1),                  # how often Ussd.Cache.ETS clears old values
  session_ttl: 300,                                         # seconds a session lasts with no answer
  encryption_key: System.fetch_env!("USSD_ENCRYPTION_KEY"), # needed for set_encrypted/get_encrypted
  gettext_backend: MyApp.Gettext,                           # needed for Menu.trans/trans_line
  arkesel_user_id: System.get_env("ARKESEL_USER_ID")        # used by Ussd.Responses.Arkesel
```
