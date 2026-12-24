defmodule Ussd do
  @moduledoc """
  Build a USSD (Unstructured Supplementary Service Data) request/response cycle out
  of `Ussd.State` modules.

      alias Ussd.Context

      context = Context.new(session_id, phone_number, input)

      Ussd.build(context)
      |> Ussd.use_initial_state(MyApp.States.Welcome)
      |> Ussd.use_response(&Ussd.Responses.AfricasTalking.respond/3)
      |> Ussd.run()

  Each call into `run/1` resolves exactly one screen: it looks up (or starts) the
  session behind `context`, asks the current `Ussd.State` which `transition/2` (or
  `back/2`/`paginate/1`) matches `context.input`, renders the resulting state's menu,
  and formats it via whatever was passed to `use_response/2`.
  """

  require Logger

  alias Ussd.{Context, ContinuingMode, Decision, Record}

  alias Ussd.Exceptions.{
    ActiveStateNotFoundError,
    InvalidConfiguratorError,
    InvalidContinueStateError,
    InvalidContinuingModeError,
    InvalidExceptionHandlerError,
    InvalidInitialStateError,
    InvalidResponseError,
    InvalidStateError,
    NextStateNotFoundError,
    NoInitialStateProvidedError
  }

  @init "__init__"
  @heal "__heal__"
  @spur "__spur__"
  @halt "__halt__"
  @curb "__curb__"
  @live "__live__"
  @stack "__stack__"
  @spots "__spots__"

  defstruct context: nil,
            store: nil,
            continuing_mode: :start,
            continuing_ttl: nil,
            continuing_state: nil,
            initial_state: nil,
            response: nil,
            exception_handler: nil

  @type t :: %__MODULE__{
          context: Context.t(),
          store: module() | nil,
          continuing_mode: ContinuingMode.t(),
          continuing_ttl: pos_integer() | nil,
          continuing_state: module() | nil,
          initial_state: module() | nil,
          response: (Context.t(), String.t(), boolean() -> term()),
          exception_handler: (Exception.t() -> String.t())
        }

  @doc "Starts a builder for the given request context."
  @spec build(Context.t()) :: t()
  def build(%Context{} = context) do
    %__MODULE__{
      context: context,
      response: fn _context, message, terminating? -> %{message: message, terminating: terminating?} end,
      exception_handler: &default_exception_message(&1, Context.input(context))
    }
  end

  @doc """
  Sets the state (or action) a brand-new session starts in. Required before `run/1`
  unless the session is already live.
  """
  @spec use_initial_state(t(), module()) :: t()
  def use_initial_state(%__MODULE__{} = ussd, module) when is_atom(module) do
    if implements?(module, Ussd.State) or implements?(module, Ussd.Action) do
      %{ussd | initial_state: module}
    else
      raise InvalidInitialStateError, module: module
    end
  end

  @doc """
  Configures resumable-session behavior for redials:

    * `:start` (default) - every dial is a brand-new session.
    * `:continue` - a redial silently resumes the previous session, kept alive for
      `ttl` after each response.
    * `:confirm` - a redial is routed to `continuing_state` (a module using
      `Ussd.State, continue: true`), which asks the caller whether to resume.

  The request that resumes a session shows its last screen again. The input that came
  with it (the redial, or the caller's "yes") is never used as that screen's answer.
  """
  @spec use_continuing_state(t(), ContinuingMode.t(), pos_integer() | nil, module() | nil) :: t()
  def use_continuing_state(%__MODULE__{} = ussd, mode, ttl \\ nil, continuing_state \\ nil) do
    unless ContinuingMode.valid?(mode), do: raise(InvalidContinuingModeError, mode: mode)

    if mode == :confirm and not valid_continue_state?(continuing_state) do
      raise InvalidContinueStateError, module: continuing_state
    end

    %{ussd | continuing_mode: mode, continuing_ttl: ttl, continuing_state: continuing_state}
  end

  @doc "Applies shared setup from a `Ussd.Configurator` module."
  @spec use_configurator(t(), module()) :: t()
  def use_configurator(%__MODULE__{} = ussd, module) when is_atom(module) do
    if implements?(module, Ussd.Configurator) do
      module.configure(ussd)
    else
      raise InvalidConfiguratorError, module: module
    end
  end

  @doc "Sets how the final message is formatted: a `Ussd.Response` module, or a 3-arity `(context, message, terminating? -> term)` function."
  @spec use_response(t(), module() | (Context.t(), String.t(), boolean() -> term())) :: t()
  def use_response(%__MODULE__{} = ussd, response) when is_function(response, 3) do
    %{ussd | response: response}
  end

  def use_response(%__MODULE__{} = ussd, module) when is_atom(module) do
    if implements?(module, Ussd.Response) do
      %{ussd | response: &module.respond/3}
    else
      raise InvalidResponseError, value: module
    end
  end

  @doc """
  Sets how an unhandled exception becomes a caller-visible message: a
  `Ussd.ExceptionHandler` module, or a 1-arity `(exception -> message)` function.

  Without one, the exception is logged and the caller sees a generic message.
  """
  @spec use_exception_handler(t(), module() | (Exception.t() -> String.t())) :: t()
  def use_exception_handler(%__MODULE__{} = ussd, handler) when is_function(handler, 1) do
    %{ussd | exception_handler: handler}
  end

  def use_exception_handler(%__MODULE__{} = ussd, module) when is_atom(module) do
    if implements?(module, Ussd.ExceptionHandler) do
      %{ussd | exception_handler: &module.handle/1}
    else
      raise InvalidExceptionHandlerError, value: module
    end
  end

  @doc "Overrides which `Ussd.Cache` implementation backs this session's `Ussd.Record` (defaults to `config :ussd, :cache`)."
  @spec use_store(t(), module()) :: t()
  def use_store(%__MODULE__{} = ussd, cache_module) when is_atom(cache_module) do
    %{ussd | store: cache_module}
  end

  @doc "Resolves one screen and returns whatever `use_response/2`'s formatter produces."
  @spec run(t()) :: term()
  def run(%__MODULE__{} = ussd) do
    keep_process_locale(fn -> respond(ussd) end)
  end

  defp respond(ussd) do
    {message, terminating?, record} =
      try do
        operate(ussd)
      rescue
        exception -> bail(ussd, exception)
      end

    if terminating? do
      :telemetry.execute([:ussd, :session, :terminated], %{}, %{context: ussd.context})
    end

    if ussd.continuing_mode != :start do
      refresh_continuing(record, terminating?, ussd.continuing_ttl)
    end

    ussd.response.(ussd.context, message, terminating?)
  end

  defp operate(%__MODULE__{context: context} = ussd) do
    own_record = Record.new(Context.uid(context), Context.gid(context), ussd.store)
    ttl = lifetime(ussd)

    resuming? = heal_pending_session(ussd, own_record)

    {record, healed?} =
      case Record.get(own_record, @heal) do
        nil ->
          {own_record, false}

        healed_uid ->
          Record.set_many(own_record, %{@heal => healed_uid, @curb => true}, ttl: ttl)
          {Record.new(healed_uid, Context.gid(context), ussd.store), true}
      end

    # States, actions and callbacks build their own records from the context, so theirs
    # has to name the session being resumed. The gateway and telemetry keep the new uid.
    context = %{context | uid: record.uid, store: ussd.store}

    apply_locale(record)

    resolved_state =
      cond do
        Record.has?(record, @init) ->
          live = Record.get(record, @live) || raise ActiveStateNotFoundError
          next = if resuming?, do: live, else: advance(live, context, record)
          keep_alive(record, next, ttl)
          next

        ussd.continuing_mode == :confirm and not healed? and not Record.has?(record, @curb) and
            Record.has?(record, @spur, public: true) ->
          track(record, @halt, true)
          ussd.continuing_state

        true ->
          initial_state = ussd.initial_state || raise NoInitialStateProvidedError
          next = actionable(initial_state, context)
          keep_alive(record, next, ttl)

          if ussd.continuing_mode != :start do
            Record.set(record, @spur, record.uid, ttl: ussd.continuing_ttl, public: true)
          end

          next
      end

    apply_locale(record)

    menu = resolved_state.render(context)

    :telemetry.execute([:ussd, :state, :entered], %{}, %{state: resolved_state, context: ussd.context})

    {content, more?} = limit(resolved_state, menu, record)

    {String.trim(content), terminating?(resolved_state, more?, context), record}
  end

  # Returns whether this very request is the one that picks the previous session back up.
  # A session that already has its own screen is being answered, not resumed.
  defp heal_pending_session(%__MODULE__{continuing_mode: :continue} = _ussd, record) do
    spur = Record.get(record, @spur, nil, public: true)

    if spur && not Record.has?(record, @curb) && not Record.has?(record, @init) do
      track_many(record, %{@heal => spur, @curb => true})
      true
    else
      false
    end
  end

  defp heal_pending_session(%__MODULE__{continuing_mode: :confirm} = ussd, record) do
    spur = Record.get(record, @spur, nil, public: true)

    if spur && Record.has?(record, @halt) && not Record.has?(record, @init) do
      continuing_state = ussd.continuing_state

      unless valid_continue_state?(continuing_state) do
        raise InvalidContinueStateError, module: continuing_state
      end

      Record.forget(record, @halt)
      track(record, @curb, true)

      confirmed? = Decision.decide(continuing_state.confirm(), Context.input(ussd.context))
      if confirmed?, do: track(record, @heal, spur)

      confirmed?
    else
      false
    end
  end

  defp heal_pending_session(_ussd, _record), do: false

  defp advance(live, context, record) do
    {direction, next} = next_state(live, context, record)
    next = actionable(next, context)

    # An action may show the same screen again, which is not a move.
    if direction == :forward and next != live do
      push_back_state(record, live)
      Record.forget(record, truncate_key(next))
    end

    next
  end

  # Returns the next state or action, and whether the customer moved forward to it.
  defp next_state(state_module, context, record) do
    input = Context.input(context)

    [&try_truncate/4, &try_paginate/4, &try_back/4, &try_transition/4]
    |> Enum.reduce_while(:no_match, fn trial, :no_match ->
      case trial.(state_module, context, record, input) do
        :no_match -> {:cont, :no_match}
        matched -> {:halt, matched}
      end
    end)
    |> case do
      :no_match -> raise NextStateNotFoundError, state: state_module
      matched -> matched
    end
  end

  defp try_truncate(state_module, context, record, input) do
    with {limit, ending, more} <- state_module.__truncate__(),
         content = state_module.render(context) |> to_string() |> String.trim(),
         true <- String.length(content) > limit,
         true <- Decision.decide(more, input) do
      items = truncated_parts(content, limit, ending)
      limit_key = truncate_key(state_module)
      current = min(Record.get(record, limit_key, 1), length(items))

      if length(items) > current do
        track_spot(record, limit_key, current + 1)
        {:matched, state_module}
      else
        :no_match
      end
    else
      _ -> :no_match
    end
  end

  defp try_paginate(state_module, context, record, input) do
    case state_module.__paginate__() do
      nil ->
        :no_match

      {next_decision, previous_decision, callback} ->
        [next: next_decision, previous: previous_decision]
        |> Enum.reject(fn {_direction, decision} -> is_nil(decision) end)
        |> Enum.reduce_while(:no_match, fn {direction, decision}, :no_match ->
          paginated? = Decision.decide(decision, input)
          uses_pagination? = function_exported?(state_module, :has_next_page?, 1)

          cond do
            not paginated? ->
              {:cont, :no_match}

            not uses_pagination? ->
              run_callback(callback, context)
              {:halt, {:matched, state_module}}

            apply_pagination(state_module, context, record, direction) ->
              run_callback(callback, context)
              {:halt, {:matched, state_module}}

            true ->
              {:cont, :no_match}
          end
        end)
    end
  end

  defp apply_pagination(state_module, context, record, direction) do
    moved? =
      case direction do
        :next -> state_module.has_next_page?(context)
        :previous -> state_module.has_previous_page?(context)
      end

    if moved? do
      delta = if direction == :next, do: 1, else: -1
      track_spot(record, state_module.__page_key__(), state_module.current_page(context) + delta)
      reset_truncate_counter(state_module, record)
    end

    moved?
  end

  defp reset_truncate_counter(state_module, record) do
    if state_module.__truncate__() do
      key = truncate_key(state_module)
      if Record.get(record, key, 1) > 1, do: track_spot(record, key, 1)
    end
  end

  defp try_back(state_module, context, record, input) do
    case state_module.__back__() do
      nil ->
        :no_match

      {decision, callback} ->
        if Decision.decide(decision, input) do
          case pop_back_state(record) do
            nil ->
              :no_match

            previous ->
              run_callback(callback, context)
              {:matched, previous}
          end
        else
          :no_match
        end
    end
  end

  defp try_transition(state_module, context, _record, input) do
    state_module.__transitions__()
    |> Enum.reduce_while(:no_match, fn {decision, to, callback}, :no_match ->
      if Decision.decide(decision, input) do
        run_callback(callback, context)
        {:halt, {:forward, to}}
      else
        {:cont, :no_match}
      end
    end)
  end

  defp push_back_state(record, state_module) do
    stack = Record.get(record, @stack, [])
    track(record, @stack, stack ++ [state_module])
  end

  defp pop_back_state(record) do
    case Record.get(record, @stack, []) do
      [] ->
        nil

      stack ->
        {previous, rest} = List.pop_at(stack, -1)
        track(record, @stack, rest)
        previous
    end
  end

  defp run_callback(nil, _context), do: :ok
  defp run_callback(callback, context) when is_function(callback, 1), do: callback.(context)
  defp run_callback(callback, _context) when is_function(callback, 0), do: callback.()

  defp actionable(module, context) do
    cond do
      implements?(module, Ussd.Action) -> actionable(module.execute(context), context)
      implements?(module, Ussd.State) -> module
      true -> raise InvalidStateError, module: module
    end
  end

  defp limit(state_module, menu, record) do
    content = menu |> to_string() |> String.trim()

    with {limit, ending, _more} <- state_module.__truncate__(),
         true <- String.length(content) > limit do
      items = truncated_parts(content, limit, ending)
      current = min(Record.get(record, truncate_key(state_module), 1), length(items))
      chunk = Enum.at(items, current - 1)

      if length(items) > current do
        {"#{chunk}\n#{ending}", true}
      else
        {chunk, false}
      end
    else
      _fits -> {content, false}
    end
  end

  defp truncated_parts(content, limit, ending) do
    Ussd.Wordwrap.chunks(content, max(1, limit - (String.length(ending) + 1)))
  end

  defp terminating?(state_module, more?, context) do
    cond do
      more? -> false
      function_exported?(state_module, :has_next_page?, 1) and state_module.has_next_page?(context) -> false
      true -> state_module.__terminate__?()
    end
  end

  defp bail(ussd, exception) do
    message = ussd.exception_handler.(exception)
    record = Record.new(Context.uid(ussd.context), Context.gid(ussd.context), ussd.store)
    {message, true, record}
  end

  # A cache that is down must not replace the message the customer is about to see.
  defp refresh_continuing(record, terminating?, ttl) do
    handle_continuing_spur(record, terminating?, ttl)
  rescue
    exception -> Logger.error("USSD session could not be kept for a redial: #{Exception.message(exception)}")
  end

  defp handle_continuing_spur(record, terminating?, ttl) do
    cond do
      terminating? ->
        Record.forget(record, @spur, public: true)

      spur = Record.get(record, @spur, nil, public: true) ->
        Record.set(record, @spur, spur, ttl: ttl, public: true)

      true ->
        :ok
    end
  end

  # One process can serve many callers, so a caller's locale must not outlive their request.
  defp keep_process_locale(fun) do
    case Application.get_env(:ussd, :gettext_backend) do
      nil ->
        fun.()

      backend ->
        locale = Gettext.get_locale(backend)

        try do
          fun.()
        after
          Gettext.put_locale(backend, locale)
        end
    end
  end

  defp apply_locale(record) do
    with backend when not is_nil(backend) <- Application.get_env(:ussd, :gettext_backend),
         locale when not is_nil(locale) <- Record.locale(record) do
      Gettext.put_locale(backend, locale)
    else
      _ -> :ok
    end
  end

  defp default_exception_message(exception, input) do
    message = exception |> Exception.message() |> hide_input(input)
    Logger.error("USSD session ended by an unhandled exception: #{message}")

    "Something went wrong. Please try again."
  end

  # Some exceptions, such as CaseClauseError, repeat what the customer typed, which may be a PIN.
  defp hide_input(message, ""), do: message

  defp hide_input(message, input) do
    message = String.replace(message, inspect(input), "[FILTERED]")

    # A shorter answer, such as "1", would hide unrelated parts of the message.
    if String.length(input) >= 4, do: String.replace(message, input, "[FILTERED]"), else: message
  end

  # Every answered request restarts the clock on the whole session, not only on the value that changed.
  defp keep_alive(record, live, ttl) do
    values = %{@live => live, @init => true, @stack => Record.get(record, @stack, [])}

    spots =
      for key <- [@spots | Record.get(record, @spots, [])], value = Record.get(record, key), into: %{}, do: {key, value}

    Record.set_many(record, Map.merge(values, spots), ttl: ttl)

    if locale = Record.locale(record), do: Record.set_locale(record, locale, ttl: ttl)
  end

  # A session has to outlive session_ttl when a redial may still resume it.
  defp lifetime(%__MODULE__{continuing_mode: :start}), do: session_ttl()
  defp lifetime(%__MODULE__{continuing_ttl: nil}), do: session_ttl()
  defp lifetime(%__MODULE__{continuing_ttl: continuing_ttl}), do: max(session_ttl(), continuing_ttl)

  defp track(record, key, value), do: Record.set(record, key, value, ttl: session_ttl())

  # The page of a list or the part of a long text, listed so that later screens keep it alive too.
  defp track_spot(record, key, value) do
    spots = Enum.uniq([key | Record.get(record, @spots, [])])
    track_many(record, %{key => value, @spots => spots})
  end

  defp track_many(record, values), do: Record.set_many(record, values, ttl: session_ttl())

  # How long the engine's own bookkeeping (live state, back-stack, pagination and
  # truncation counters) survives with no further requests, so an abandoned mid-flow
  # session doesn't sit in Ussd.Cache forever. Override with
  # config :ussd, :session_ttl, seconds.
  defp session_ttl, do: Application.get_env(:ussd, :session_ttl, 300)

  defp truncate_key(state_module), do: "trunc:#{inspect(state_module)}"

  defp valid_continue_state?(module) do
    is_atom(module) and not is_nil(module) and implements?(module, Ussd.State) and
      implements?(module, Ussd.ContinueState) and function_exported?(module, :__continue__?, 0) and
      module.__continue__?()
  end

  defp implements?(module, behaviour) when is_atom(module) and not is_nil(module) do
    Code.ensure_loaded?(module) and
      behaviour in (module.module_info(:attributes) |> Keyword.get_values(:behaviour) |> List.flatten())
  end

  defp implements?(_module, _behaviour), do: false
end
