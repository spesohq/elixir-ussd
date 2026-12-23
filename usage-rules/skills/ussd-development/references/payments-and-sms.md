# Payments and SMS with the Speso API

The full API is described in https://docs.speso.co/openapi.json. Check it before using an endpoint not shown here, and never guess one.

## The rules

- Send `Authorization: Bearer {key}` to `https://business.speso.co/api/v1`. A key starting with `sk_test_` moves no money and sends no SMS. Use it for development.
- Never start a payment while the customer's request is waiting. Save the order, end the session, and let a background job start the collection. The Mobile Money prompt may not appear while the USSD session is still open.
- The first answer to a live collection is `processing`. That is not paid. Deliver only when the status is `completed`.
- Use one `order_id` for each order, and the same one when you retry. A repeat returns `409`, so a customer is never charged twice.
- Webhooks can arrive more than once. Handling one twice must change nothing.
- The customer pays Speso's fee on top of `amount`. Do not add it yourself.
- There are three secrets: the API key, the USSD secret and the webhook secret. The two signatures have different formats.

## Setup

```elixir
# config/runtime.exs
config :my_app,
  speso_key: System.fetch_env!("SPESO_API_KEY"),
  speso_sender_id: System.fetch_env!("SPESO_SENDER_ID"),
  speso_ussd_secret: System.fetch_env!("SPESO_USSD_SECRET"),
  speso_webhook_secret: System.fetch_env!("SPESO_WEBHOOK_SECRET")
```

Set fake values in `config/test.exs`, and read the real ones only outside the test environment. The sender ID must be approved by Speso before live SMS work. It has at most 11 characters.

## Client

This uses `Req`. Check that it is in `deps` in `mix.exs` for every environment, because another package may bring it in for development only:

```elixir
defmodule MyApp.Speso do
  def collect(order) do
    Req.post(request(),
      url: "/collections",
      json: %{
        order_id: order.reference,
        mobile: order.phone,
        network: order.network,
        amount: order.amount_pesewas / 100,
        description: "Order #{order.reference}"
      }
    )
  end

  def collection(order_id), do: Req.get(request(), url: "/collections/#{order_id}")

  def send_sms(phone, message, idempotency_key) do
    Req.post(request(),
      url: "/messages/send",
      headers: [{"idempotency-key", idempotency_key}],
      json: %{
        sender_id: Application.fetch_env!(:my_app, :speso_sender_id),
        phone: phone,
        message: message
      }
    )
  end

  defp request do
    [
      base_url: "https://business.speso.co/api/v1",
      auth: {:bearer, Application.fetch_env!(:my_app, :speso_key)},
      receive_timeout: 15_000,
      retry: false
    ]
    |> Keyword.merge(Application.get_env(:my_app, :speso_req_options, []))
    |> Req.new()
  end
end
```

In `config/test.exs`, set `speso_req_options: [plug: {Req.Test, MyApp.Speso}]`, then use `Req.Test.stub/2`.

`collect/1` and `collection/1` both return a body with `"order_id"`, `"speso_reference"` and `"status"`.

## Orders

The table needs at least `reference` (unique), `phone`, `network`, `amount_pesewas`, `status` and `speso_reference`. `reference` is the `order_id`, at most 50 characters. `Ecto.UUID.generate()` works.

Payments need jobs that survive a restart. This uses Oban. If the app has no job queue, ask before adding one. A plain `Task` loses the payment when the server restarts.

```elixir
defmodule MyApp.Orders do
  import Ecto.Query

  alias MyApp.{Orders.Order, Repo}

  def get_by_reference(reference), do: Repo.get_by(Order, reference: reference)

  @doc "Safe to call many times: only the first final status counts."
  def settle(%Order{id: id}, status, speso_reference) when status in ["completed", "failed"] do
    new_status = if status == "completed", do: "paid", else: "failed"
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.transaction(fn ->
      {changed, _} =
        Repo.update_all(
          from(o in Order, where: o.id == ^id and o.status == "pending"),
          set: [status: new_status, speso_reference: speso_reference, updated_at: now]
        )

      if changed == 1 and new_status == "paid" do
        Oban.insert!(MyApp.Workers.FulfilOrder.new(%{order_id: id}))
      end
    end)

    :ok
  end

  def settle(%Order{}, _status, _speso_reference), do: :ok
end
```

Give delivery its own statuses after `paid`, such as `delivered` and `delivery_failed`.

## Start the payment

In the action behind the confirmation screen, insert the order and the job in one transaction. Schedule the job with `StartCollection.new(%{order_id: order.id}, schedule_in: 3)`. Then return a last screen such as "Approve the payment prompt on your phone".

```elixir
defmodule MyApp.Workers.StartCollection do
  use Oban.Worker, queue: :payments, max_attempts: 5

  require Logger

  alias MyApp.{Orders, Repo, Speso}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"order_id" => id}}) do
    case Repo.get!(Orders.Order, id) do
      %{status: "pending"} = order -> start(order)
      _settled -> :ok
    end
  end

  defp start(order) do
    case Speso.collect(order) do
      {:ok, %{status: 201, body: body}} ->
        Orders.settle(order, body["status"], body["speso_reference"])

      {:ok, %{status: 409}} ->
        check_existing(order)

      {:ok, %{status: 422, body: body}} ->
        Logger.error("Speso refused order #{order.reference}: #{inspect(body["errors"])}")
        Orders.settle(order, "failed", nil)

      {:ok, %{status: 429} = response} ->
        {:snooze, retry_after(response)}

      {:ok, %{status: status}} when status in [401, 403] ->
        {:cancel, "Speso returned #{status}"}

      {:ok, response} ->
        {:error, "Speso returned #{response.status}"}

      {:error, exception} ->
        {:error, exception}
    end
  end

  defp retry_after(response) do
    case Req.Response.get_header(response, "retry-after") do
      [seconds | _] -> String.to_integer(seconds)
      [] -> 60
    end
  end

  defp check_existing(order) do
    case Speso.collection(order.reference) do
      {:ok, %{status: 200, body: body}} -> Orders.settle(order, body["status"], body["speso_reference"])
      {:ok, response} -> {:error, "Speso returned #{response.status}"}
      {:error, exception} -> {:error, exception}
    end
  end
end
```

Add the `payments` queue to the Oban config. With SQLite, also set `engine: Oban.Engines.Lite`. With a test key the first answer is already `completed`, so the order is settled at once. With a live key the webhook settles it.

## Webhook

This needs the raw body, kept by `MyAppWeb.RawBody` in the main skill. Route it through a pipeline with only `plug :accepts, ["json"]`.

```elixir
defmodule MyAppWeb.SpesoWebhookController do
  use MyAppWeb, :controller

  require Logger

  alias MyApp.Orders

  def create(conn, params) do
    if signed?(conn) do
      handle(Orders.get_by_reference(params["order_id"] || ""), params)
      send_resp(conn, 204, "")
    else
      send_resp(conn, 401, "")
    end
  end

  defp handle(nil, _params), do: :ok

  defp handle(order, params) do
    if round(params["amount"] * 100) == order.amount_pesewas do
      Orders.settle(order, params["status"], params["speso_reference"])
    else
      Logger.error("Speso webhook amount does not match order #{order.reference}")
    end
  end

  defp signed?(conn) do
    secret = Application.fetch_env!(:my_app, :speso_webhook_secret)
    header = conn |> get_req_header("x-speso-signature") |> List.first("")

    with [_, timestamp, signature] <- Regex.run(~r/\At=(\d+),v1=([a-f0-9]{64})\z/, header),
         true <- abs(System.system_time(:second) - String.to_integer(timestamp)) <= 300 do
      payload = "#{timestamp}.#{conn.assigns[:raw_body]}"
      expected = :crypto.mac(:hmac, :sha256, secret, payload) |> Base.encode16(case: :lower)

      Plug.Crypto.secure_compare(signature, expected)
    else
      _ -> false
    end
  end
end
```

Sign the raw body, not JSON you encoded again. Speso retries when it gets no `2xx` within 15 seconds, so do slow work in a job.

## Check payments with no webhook

Webhooks can be missed. Run a job every five minutes that takes `pending` orders older than five minutes, calls `Speso.collection/1`, and passes the status to `Orders.settle/3`. A `404` means the payment never started. Mark the order failed if it is more than an hour old. `StartCollection` skips orders that are no longer pending, so it cannot charge for it later. Log orders that are still pending after a day.

## SMS

Send SMS from a job, never from a screen. Build the idempotency key from the order, such as `"receipt-#{order.reference}"`, so a retry does not send a second SMS.

- Speso remembers the key for 24 hours, including failed requests. A retry with the same key may get the first error again, so log an SMS that fails every attempt. Do not switch keys after a timeout or a `5xx`, because the first SMS may have been sent.
- `402` means the SMS balance is empty. Retrying does not help, so log it. After a top-up, send it again with a new key.
- Never put a PIN or password in an SMS. For one-time codes, use `/otp/request` and `/otp/verify`.

## Errors

| Code | What to do |
| --- | --- |
| `401`, `403` | Stop and log it. The key or the account setup is wrong. |
| `409` | Look up the first collection with the same `order_id`. |
| `422` | Do not retry. Fix the field named in `errors`. |
| `429` | Wait for the seconds in `Retry-After`. Collections allow 60 requests a minute, SMS 30. |
| `502`, `503`, timeout | The payment may have started. Retry with the same `order_id`, never a new one. |

## Payouts

Sending money out needs the user's clear approval, a signed request and usually an IP allowlist. Read "Signed requests" and "Payouts" in the API description first.
