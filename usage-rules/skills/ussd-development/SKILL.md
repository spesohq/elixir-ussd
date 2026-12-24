---
name: ussd-development
description: "Use when building or changing a USSD app with the Elixir ussd package: planning the menus, storing customers and orders, PINs, charging Mobile Money, sending SMS, webhooks, languages, resuming dropped calls, custom provider responses, admin pages, tests and going live."
license: MIT
metadata:
  author: speso
---
# Building a USSD app with Elixir

The package's `usage-rules.md` covers states, decisions, actions and records. This skill covers the app around them.

Read these when you reach that part:

- `references/payments-and-sms.md`: charge Mobile Money, handle webhooks and send SMS with the Speso API.
- `references/advanced-features.md`: languages, resuming a dropped call, other providers, custom responses and decisions, events, a shared cache.

## 1. Agree what the app does

Do not invent business rules. Look for them in the request and the code. Ask the user about anything missing that changes money, data or what customers can do, in one short list:

- Who can use it: anyone who dials, or registered customers only?
- What it sells or shows, the prices, and the smallest and largest amounts.
- What needs a PIN, and what happens after too many wrong ones.
- How customers pay, and who delivers the product after payment. Speso takes the payment and sends the SMS. It does not deliver airtime, data or goods, so that needs a supplier the user names.
- What the customer sees when payment fails or delivery is delayed.
- Which languages, and which USSD provider.

If you cannot ask, choose the safest simple option, put it in the app's config, and list every assumption in your final message. Never make up a supplier's API: write a behaviour with a fake implementation, and say it is not real yet.

Then write the flow down before coding: each screen, its text, and where each answer leads.

## 2. Design for USSD limits

- Your server has 8 seconds to reply to Speso. Do anything slow in a background job, such as payments, SMS and supplier calls.
- A session closes after 5 minutes without an answer, or after 30 requests. Keep flows short.
- Keep each screen under 160 characters. Paginate lists, and use `truncate` for long text.
- Use `0` for back on every screen after the first. Do not also use it as a list item. On a screen that asks for a PIN, match it with `Regex.new(~r/^0$/)`, because `Equal.new("0")` also matches the PIN `0000`.
- Show a confirmation screen with the full details before anything that costs money.
- When an answer is wrong, say so. Send `Fallback` to an error screen with `back Fallback.new()`, which returns to the question. Do not use a `transition` to return, because that leaves the error screen in the back history.
- Letters outside the basic SMS alphabet, such as `ç`, `ê` or `ɛ`, can cut the limit to about 70 characters for the whole screen or SMS. Shorten those texts, or leave the accent out.

## 3. Structure the app

| Part | Where it goes |
| --- | --- |
| Screens | `MyApp.Ussd.States` |
| Choosing a screen in code | `MyApp.Ussd.Actions` |
| Business logic | Contexts such as `MyApp.Orders`, called from actions and callbacks |
| Slow work | Background jobs, such as Oban workers |
| Answers during the call | `Ussd.Record`, with a `ttl:` |
| Customers, orders, balances | Database tables |

- `Ussd.Record` is temporary. Anything needed after the call belongs in the database.
- Write to the database in a transition `callback:` or an action, never in `render/1`. `render/1` can run twice for one request.
- Store money as whole pesewas in an integer column, never as a float. Store phone numbers in one format: Speso sends `233244123456`.
- Save the price on the order, so later price changes do not alter it.
- Calculate prices on the server when you create the order. Decisions in a `transition` are built when the app compiles, so check limits that come from runtime config in a custom decision. See `references/advanced-features.md`.
- To choose from a list, save the IDs in the order the customer saw them, and find the answer in those. Never count again in a new query: if an item was removed meanwhile, the customer gets the wrong one. See `references/advanced-features.md`.

## 4. Identify customers and protect PINs

- `Ussd.Context.gid/1` is the phone number. Trust it only after checking the request signature.
- Store a PIN hashed, with a library such as `pbkdf2_elixir` or `bcrypt_elixir`. Never log it, and add `redact: true` to the schema field.
- Phoenix logs request parameters at the debug level, and `input` holds the PIN. Add `config :phoenix, :filter_parameters, ["password", "input"]`. Error messages can repeat an answer too, such as `no case clause matching: "7391"`, so do not log `Exception.message/1` from your own exception handler without removing the input.
- If a PIN must wait between two screens, such as "enter it again", use `set_encrypted/4` with a short `ttl:`, then forget it.
- Limit wrong PINs for each phone number, not each session, because redialing starts a new session. Keep `failed_pin_attempts` and `pin_locked_until` on the customer, increase the count with `Repo.update_all(query, inc: [...])` before checking the PIN, so calls at the same time cannot get extra guesses. Reset both after a correct PIN.

## 5. Receive the request

Speso signs the exact body it sends, but Phoenix discards the body after reading the JSON. Keep a copy:

```elixir
defmodule MyAppWeb.RawBody do
  def read(conn, opts) do
    case Plug.Conn.read_body(conn, opts) do
      {:ok, body, conn} -> {:ok, body, Plug.Conn.assign(conn, :raw_body, body)}
      other -> other
    end
  end
end
```

Add `body_reader: {MyAppWeb.RawBody, :read, []}` to the `Plug.Parsers` already in the endpoint. Then check the signature:

```elixir
defmodule MyAppWeb.VerifySpeso do
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    secret = Application.fetch_env!(:my_app, :speso_ussd_secret)
    digest = :crypto.mac(:hmac, :sha256, secret, conn.assigns[:raw_body] || "")
    expected = "sha256=" <> Base.encode16(digest, case: :lower)
    received = conn |> get_req_header("x-speso-signature") |> List.first("")

    if Plug.Crypto.secure_compare(received, expected) do
      conn
    else
      conn |> send_resp(401, "") |> halt()
    end
  end
end
```

Use a pipeline with `plug :accepts, ["json"]` and `plug MyAppWeb.VerifySpeso`, not the `:browser` one, which needs a CSRF token. `Ussd.run/1` returns a map for Speso, so reply with `json(conn, reply)`.

Speso sends `session_id`, `msisdn`, `network` (`MTN`, `VOD` or `ATL`), `input` and `type`. `type` is `initiation` when the customer dials, and `response` after that. Pass the network to your screens with `Ussd.Context.with_bag(context, %{network: params["network"]})`.

## 6. Admin pages

- Build them only if the user asked. Use what the app already has, such as LiveView. Ask before adding an admin package.
- Put them behind login and an authorization check. Customers who dial in are not admin users, so keep them in separate tables.
- Useful pages: orders with a status filter, one order's history, customers, and products with prices.
- Mask phone numbers in logs, and never show PINs.

## 7. Test

- Test each path: success, wrong input, back, wrong PIN, locked PIN and an empty list.
- `Ussd.Test` dials from a random number that you cannot set. Use it for flows that do not look up the customer, and add values such as the network with `additional(%{network: "MTN"})` before `start()`.
- When the phone number matters, post signed requests to your endpoint with a helper like the one below. Use one `session_id` for each call.
- `Ussd.Responses.Speso` returns `"message"` and `"action"`. `"action"` is `"prompt"` while the session is open and `"end"` on the last screen.
- Fake the API with `Req.Test`, so tests never call Speso.
- Finish with `mix ussd.lint` and `mix test`. Lint cannot see where an action leads, so it may warn that those screens are not reached.

```elixir
defp dial(conn, session_id, phone, input \\ "") do
  body = Jason.encode!(%{session_id: session_id, msisdn: phone, network: "MTN", input: input})
  secret = Application.fetch_env!(:my_app, :speso_ussd_secret)
  signature = :crypto.mac(:hmac, :sha256, secret, body) |> Base.encode16(case: :lower)

  conn
  |> put_req_header("content-type", "application/json")
  |> put_req_header("x-speso-signature", "sha256=" <> signature)
  |> post("/ussd", body)
  |> json_response(200)
end
```

## 8. Go live

Give the user this list. Do not deploy or use live keys yourself unless they ask.

- The live API key, the USSD secret, the webhook secret and `:ussd, :encryption_key` are read in `config/runtime.exs`, not kept in the code.
- Migrations have run, and the job queue is running.
- Sessions are in memory by default, so a restart ends open calls and a second node cannot see them. With more than one node, set a shared `Ussd.Cache`.
- The USSD callback URL is set on the extension, and the webhook URL is set on the Developer page. Both use `https://`.
- Someone has dialed the code from a real phone on each network and made a small payment.
