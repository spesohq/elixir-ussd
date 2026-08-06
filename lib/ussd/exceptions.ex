defmodule Ussd.Exceptions.UniqueIdentifierEmptyError do
  @moduledoc "Raised when a `Ussd.Context` is built with an empty `uid`."
  defexception message: "the unique identifier (uid) must not be empty"
end

defmodule Ussd.Exceptions.GlobalIdentifierEmptyError do
  @moduledoc "Raised when a `Ussd.Context` is built with an empty `gid`."
  defexception message: "the global identifier (gid) must not be empty"
end

defmodule Ussd.Exceptions.NoInitialStateProvidedError do
  @moduledoc "Raised by `Ussd.run/1` when no initial state was set via `Ussd.use_initial_state/2`."
  defexception message: "no initial state was provided; call Ussd.use_initial_state/2 before Ussd.run/1"
end

defmodule Ussd.Exceptions.ActiveStateNotFoundError do
  @moduledoc "Raised when a session is marked as initialized but its active state is missing from the record."
  defexception message: "session is initialized but has no active state on record"
end

defmodule Ussd.Exceptions.NextStateNotFoundError do
  @moduledoc """
  Raised when a `Ussd.State` has no `transition`, `back`, `paginate` or `terminate`
  clause that matches the caller's input.
  """
  defexception [:state]

  @impl true
  def message(%{state: state}), do: "no transition matched the input for state #{inspect(state)}"
end

defmodule Ussd.Exceptions.InvalidStateError do
  @moduledoc "Raised when an `Ussd.Action` chain resolves to a module that isn't a `Ussd.State`."
  defexception [:module]

  @impl true
  def message(%{module: module}), do: "#{inspect(module)} does not implement the Ussd.State behaviour"
end

defmodule Ussd.Exceptions.InvalidInitialStateError do
  @moduledoc "Raised when `Ussd.use_initial_state/2` is given a module that isn't a `Ussd.State`."
  defexception [:module]

  @impl true
  def message(%{module: module}), do: "#{inspect(module)} does not implement the Ussd.State behaviour"
end

defmodule Ussd.Exceptions.InvalidContinueStateError do
  @moduledoc "Raised when continuing mode is `:confirm` but no valid continuing state (`continue: true`, with `confirm/0`) was given."
  defexception [:module]

  @impl true
  def message(%{module: module}) do
    "#{inspect(module)} is not a valid continuing state; declare it with `use Ussd.State, continue: true` and a confirm/0 callback"
  end
end

defmodule Ussd.Exceptions.InvalidContinuingModeError do
  @moduledoc "Raised when `Ussd.use_continuing_state/4` is given something other than `:start`, `:continue` or `:confirm`."
  defexception [:mode]

  @impl true
  def message(%{mode: mode}), do: "#{inspect(mode)} is not a valid continuing mode (expected :start, :continue or :confirm)"
end

defmodule Ussd.Exceptions.InvalidConfiguratorError do
  @moduledoc "Raised when `Ussd.use_configurator/2` is given a module that doesn't implement `Ussd.Configurator`."
  defexception [:module]

  @impl true
  def message(%{module: module}), do: "#{inspect(module)} does not implement the Ussd.Configurator behaviour"
end

defmodule Ussd.Exceptions.InvalidResponseError do
  @moduledoc "Raised when `Ussd.use_response/2` is given something that isn't a 2-arity function or a `Ussd.Response` module."
  defexception [:value]

  @impl true
  def message(%{value: value}), do: "#{inspect(value)} is not a valid response (expected a 2-arity function or a Ussd.Response module)"
end

defmodule Ussd.Exceptions.InvalidExceptionHandlerError do
  @moduledoc "Raised when `Ussd.use_exception_handler/2` is given something that isn't a 1-arity function or a `Ussd.ExceptionHandler` module."
  defexception [:value]

  @impl true
  def message(%{value: value}) do
    "#{inspect(value)} is not a valid exception handler (expected a 1-arity function or a Ussd.ExceptionHandler module)"
  end
end

defmodule Ussd.Exceptions.NoEncryptionKeyConfiguredError do
  @moduledoc """
  Raised by `Ussd.Record.set_encrypted/4` and `get_encrypted/4` when no encryption key
  is configured. Set `config :ussd, :encryption_key, "..."` (any length; it is hashed
  down to an AES-256 key).
  """
  defexception message: "no encryption key configured; set config :ussd, :encryption_key, \"...\""
end

defmodule Ussd.Exceptions.NoGettextBackendConfiguredError do
  @moduledoc """
  Raised by `Ussd.Menu.trans/4` when no Gettext backend is configured.

  Add `:gettext` to your dependencies and set `config :ussd, :gettext_backend, MyApp.Gettext`.
  """
  defexception message: "no Gettext backend configured; set config :ussd, :gettext_backend, MyApp.Gettext"
end
