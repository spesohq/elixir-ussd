defmodule Ussd.State do
  @moduledoc """
  A screen in a USSD flow.

      defmodule MyApp.States.Welcome do
        use Ussd.State, initial: true

        alias Ussd.Decisions.Equal

        transition Equal.new("1"), to: MyApp.States.Airtime
        transition Equal.new("2"), to: MyApp.States.DataBundle

        @impl Ussd.State
        def render(_context) do
          Ussd.Menu.build()
          |> Ussd.Menu.line("Welcome")
          |> Ussd.Menu.listing(["Airtime", "Data Bundle"])
        end
      end

  `use Ussd.State` accepts:

    * `:initial` - advisory metadata (default `false`) read by `mix ussd.lint` to
      auto-discover flow entry points when none are given explicitly. It is not
      enforced by `Ussd.use_initial_state/2`.
    * `:continue` - when `true`, also requires `@behaviour Ussd.ContinueState` (a
      `confirm/0` callback), and marks this state eligible as the
      `continuing_state` argument to `Ussd.use_continuing_state/4`.

  Inside the module body, five macros build the state's routing:

    * `transition(decision, to: Module, callback: fun \\\\ nil)` - repeatable; the
      first one whose decision matches the input wins.
    * `back(decision, callback: fun \\\\ nil)` - returns to whatever state pushed
      this one onto the session's back-stack.
    * `paginate(next: decision, previous: decision \\\\ nil, callback: fun \\\\ nil)` -
      requires `use Ussd.Pagination` in the same module.
    * `truncate(limit: n, ending: string, more: decision)` - caps how much of
      `render/1`'s output is returned per screen.
    * `terminate()` - marks this state as ending the session once reached with no
      further input expected.

  A state with none of these raises `Ussd.Exceptions.NextStateNotFoundError` the
  moment it's reached with input that doesn't match anything - `mix ussd.lint` finds
  these before your users do.
  """

  @callback render(Ussd.Context.t()) :: Ussd.Menu.t()

  defmacro __using__(opts) do
    initial = Keyword.get(opts, :initial, false)
    continue = Keyword.get(opts, :continue, false)

    continue_behaviour =
      if continue do
        quote do
          @behaviour Ussd.ContinueState
        end
      end

    quote do
      @behaviour Ussd.State
      unquote(continue_behaviour)

      Module.register_attribute(__MODULE__, :ussd_transitions, accumulate: true)

      @ussd_back nil
      @ussd_paginate nil
      @ussd_truncate nil
      @ussd_terminate false
      @ussd_initial unquote(initial)
      @ussd_continue unquote(continue)

      import Ussd.State, only: [transition: 2, back: 1, back: 2, paginate: 1, truncate: 1, terminate: 0]

      @before_compile Ussd.State
    end
  end

  @doc "Registers a routing rule: when `decision` matches the input, move to `to:`."
  defmacro transition(decision, opts) do
    to = Keyword.fetch!(opts, :to)
    callback = Keyword.get(opts, :callback)

    quote do
      @ussd_transitions {unquote(decision), unquote(to), unquote(callback)}
    end
  end

  @doc "Registers this state's back-navigation rule."
  defmacro back(decision, opts \\ []) do
    callback = Keyword.get(opts, :callback)

    quote do
      @ussd_back {unquote(decision), unquote(callback)}
    end
  end

  @doc "Registers this state's pagination rule. Requires `use Ussd.Pagination`."
  defmacro paginate(opts) do
    next = Keyword.fetch!(opts, :next)
    previous = Keyword.get(opts, :previous)
    callback = Keyword.get(opts, :callback)

    quote do
      @ussd_paginate {unquote(next), unquote(previous), unquote(callback)}
    end
  end

  @doc "Registers this state's response-truncation rule."
  defmacro truncate(opts) do
    limit = Keyword.fetch!(opts, :limit)
    ending = Keyword.fetch!(opts, :ending)
    more = Keyword.fetch!(opts, :more)

    quote do
      @ussd_truncate {unquote(limit), unquote(ending), unquote(more)}
    end
  end

  @doc "Marks this state as ending the session once reached."
  defmacro terminate do
    quote do
      @ussd_terminate true
    end
  end

  defmacro __before_compile__(_env) do
    quote do
      @doc false
      def __initial__?, do: @ussd_initial

      @doc false
      def __continue__?, do: @ussd_continue

      @doc false
      def __transitions__, do: Enum.reverse(@ussd_transitions)

      @doc false
      def __back__, do: @ussd_back

      @doc false
      def __paginate__, do: @ussd_paginate

      @doc false
      def __truncate__, do: @ussd_truncate

      @doc false
      def __terminate__?, do: @ussd_terminate
    end
  end
end
