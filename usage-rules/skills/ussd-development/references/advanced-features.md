# Advanced USSD features

## Lists the customer can choose from

Numbers continue across pages, so each number always means the same item:

```elixir
defmodule MyApp.Ussd.States.Bundles do
  use Ussd.State
  use Ussd.Pagination, per_page: 3

  alias Ussd.Decisions.{Equal, Fallback}
  alias Ussd.Menu

  paginate next: Equal.new("#"), previous: Equal.new("*")
  back Equal.new("0")
  transition Fallback.new(), to: MyApp.Ussd.Actions.ChooseBundle

  @impl Ussd.Pagination
  def get_items(_context), do: ["1GB", "2GB", "5GB", "10GB"]

  @impl Ussd.State
  def render(context) do
    Menu.build()
    |> Menu.listing(get_items(context), spacer: ". ", page: current_page(context), per_page: 3)
    |> add_line(has_next_page?(context), "#. More")
    |> add_line(has_previous_page?(context), "*. Previous")
    |> Menu.text("0. Back")
  end

  defp add_line(menu, true, text), do: Menu.line(menu, text)
  defp add_line(menu, false, _text), do: menu
end
```

In real apps, `get_items/1` reads the database in a fixed order. An item can be removed while the customer is choosing, which moves the others up. So save the IDs the customer sees, and find the answer in those:

```elixir
# In render/1, the one thing to save there. Running it twice does no harm.
Ussd.Record.set(record, "bundle_ids", Enum.map(bundles, & &1.id), ttl: 3600)

# In the action
with {position, ""} when position > 0 <- Integer.parse(Ussd.Context.input(context)),
     id when id != nil <- Enum.at(Ussd.Record.get(record, "bundle_ids", []), position - 1) do
  Repo.get(Bundle, id)
else
  _no_match -> nil
end
```

Use one query for both the names and the IDs. If the result is `nil`, return a screen that says the item is not available. `back` works across actions, because only screens are remembered. A list opens on the page the customer last saw in that session.

`Ussd.Record` also has `has?/3`, `set_many/3`, `get_many/4`, `increment/4`, `forget/3` and `forget_many/3`.

## Languages

Add `{:gettext, "~> 1.0"}`, and name the backend with `config :ussd, :gettext_backend, MyApp.Gettext`. Phoenix apps already have one, usually `MyAppWeb.Gettext`. Texts go in the `default` domain, in `priv/gettext/fr/LC_MESSAGES/default.po`.

```elixir
Ussd.Menu.build()
|> Ussd.Menu.trans_line("Welcome, %{name}", %{name: "Ama"})
|> Ussd.Menu.trans("0. Back")
```

`mix gettext.extract` does not find these texts, so add them to the `.po` files yourself. Add each `msgid` to `priv/gettext/default.pot` too. If that file exists and a text is missing from it, `mix gettext.extract --merge` deletes the translation.

Save the choice in a transition callback. The next screen, and the rest of the session, use it:

```elixir
def use_french(context) do
  Ussd.Record.new(Ussd.Context.uid(context), Ussd.Context.gid(context))
  |> Ussd.Record.set_locale("fr", ttl: 3600)
end
```

`set_locale/3` lasts for one session. To remember it, save the language on the customer. Then start the app with an action that reads it, calls `set_locale/3`, and returns the home screen.

Some letters, such as `ɛ` and `ɔ`, do not show on every phone, so test them on a real one.

## Resume a dropped call

```elixir
Ussd.build(context)
|> Ussd.use_continuing_state(:confirm, 300, MyApp.Ussd.States.Resume)
|> Ussd.use_initial_state(MyApp.Ussd.States.Welcome)
|> Ussd.run()
```

- `:continue` resumes without asking and needs no third argument. `:confirm` asks first. `:start`, the default, always starts again.
- The customer sees their last screen again, with their saved answers. A session that reached its last screen is not offered again.
- Ask for the PIN again before taking money in a resumed session.
- The screen that asks runs in the new session, before your first screen or action, so it does not know the language yet. If the app has languages, also save the choice with `Ussd.Record.set(record, "language", "fr", ttl: 86_400, public: true)`. Read it there with `Ussd.Record.get(record, "language", "en", public: true)`, and pass it on: `Ussd.Menu.trans_line(menu, "Continue?", %{}, language)`.

The screen that asks uses `continue: true`. `confirm/0` returns the decision that means yes. Any other answer starts again, so it needs no transitions:

```elixir
defmodule MyApp.Ussd.States.Resume do
  use Ussd.State, continue: true

  @impl Ussd.ContinueState
  def confirm, do: Ussd.Decisions.Equal.new("1")

  @impl Ussd.State
  def render(_context) do
    Ussd.Menu.build()
    |> Ussd.Menu.line("Continue where you stopped?")
    |> Ussd.Menu.line("1. Yes")
    |> Ussd.Menu.text("2. Start again")
  end
end
```

Test it with `timeout/2`, which waits that many seconds and then redials:

```elixir
build(MyApp.Ussd.States.Welcome)
|> use_continuing_state(:confirm, 300, MyApp.Ussd.States.Resume)
|> start()
|> input("1")
|> timeout(1)
|> assert_see("Continue where you stopped?")
|> input("1")
|> assert_see("Enter amount")
```

## Providers and custom responses

The package has response modules for Speso, Africa's Talking, Arkesel, Moolre, Nalo and Nsano. Each provider also names its request fields differently, so read its docs before mapping them to `Ussd.Context.new/3`. Arkesel needs `config :ussd, :arkesel_user_id`. Africa's Talking returns text, so reply with `text(conn, reply)`.

For any other provider, run `mix ussd.gen.response MyGateway`:

```elixir
defmodule MyApp.Ussd.Responses.MyGateway do
  @behaviour Ussd.Response

  @impl Ussd.Response
  def respond(context, message, terminating?) do
    %{session: Ussd.Context.uid(context), text: message, finished: terminating?}
  end
end
```

Some providers send every answer joined together, such as `1*2*50`. Pass only the latest answer to `Ussd.Context.new/3`.

## Custom decisions

Run `mix ussd.gen.decision PhoneNumber`, then implement `decide/2`:

```elixir
defmodule MyApp.Ussd.Decisions.PhoneNumber do
  defstruct []

  def new, do: %__MODULE__{}

  defimpl Ussd.Decision do
    def decide(_decision, actual), do: actual =~ ~r/\A(0|233)[25]\d{8}\z/
  end
end
```

A decision only looks at the text. It can read runtime config, so use one for limits: match the format with a regex, convert with `String.to_integer/1`, then compare with `Application.fetch_env!/2` inside `decide/2`.

If the check needs the database, use an action.

## Shared setup

Put the response and exception handler in a configurator when more than one endpoint uses them: `Ussd.use_configurator(ussd, MyApp.Ussd.Configurators.Default)`. Its `configure/1` takes the builder and returns it.

## Events

- `[:ussd, :state, :entered]` has `state` and `context` in its metadata. Use it to count visits.
- `[:ussd, :session, :terminated]` has `context`. It is not sent when a customer hangs up.

Attach handlers with `:telemetry.attach/4`. They run while the customer waits, so do slow work in a job.

## A shared cache

With more than one node, implement the six `Ussd.Cache` callbacks for a store such as Redis: `get/2`, `set/3`, `has?/1`, `increment/2`, `decrement/2` and `forget/1`. `ttl` is in seconds, or `nil` to never expire. Values can be any Elixir term, so store them with `:erlang.term_to_binary/1`. Keep `increment/2` and `decrement/2` atomic. Set it with `config :ussd, :cache, MyApp.RedisCache`.
