defmodule Ussd.Pagination do
  @moduledoc """
  Mix into a state alongside a `paginate/1` declaration to page a long listing
  without hand-rolling the bookkeeping:

      defmodule MyApp.States.Products do
        use Ussd.State
        use Ussd.Pagination, per_page: 5

        alias Ussd.Decisions.Equal

        paginate next: Equal.new("#"), previous: Equal.new("0")
        transition Ussd.Decisions.Fallback.new(), to: MyApp.States.ProductDetail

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

  Requires `get_items/1`; `per_page` can be given either as the `:per_page` option to
  `use Ussd.Pagination` or by implementing `per_page/1` yourself.
  """

  @doc "The full, unpaged list of items being paginated."
  @callback get_items(Ussd.Context.t()) :: list()

  @doc "How many items to show per page. Auto-implemented when `use Ussd.Pagination, per_page: n` is given."
  @callback per_page(Ussd.Context.t()) :: pos_integer()

  defmacro __using__(opts) do
    per_page = Keyword.get(opts, :per_page)

    quote do
      @behaviour Ussd.Pagination

      if unquote(per_page) do
        @impl Ussd.Pagination
        def per_page(_context), do: unquote(per_page)

        defoverridable per_page: 1
      end

      @doc "The page this session is on (1-indexed; defaults to 1), or the last page if the list has become shorter."
      @spec current_page(Ussd.Context.t()) :: pos_integer()
      def current_page(context) do
        record = Ussd.Record.new(Ussd.Context.uid(context), Ussd.Context.gid(context), context.store)

        case Ussd.Record.get(record, page_key(), 1) do
          1 -> 1
          page -> min(page, last_page(context))
        end
      end

      @doc "The last page number, given `get_items/1`'s length and `per_page/1`."
      @spec last_page(Ussd.Context.t()) :: pos_integer()
      def last_page(context) do
        item_count = context |> get_items() |> length()
        max(1, ceil(item_count / per_page(context)))
      end

      @doc "Whether the session is currently on the first page."
      @spec first_page?(Ussd.Context.t()) :: boolean()
      def first_page?(context), do: current_page(context) == 1

      @doc "Whether the session is currently on the last page."
      @spec last_page?(Ussd.Context.t()) :: boolean()
      def last_page?(context), do: current_page(context) == last_page(context)

      @doc "Whether there's a page after the current one to move `paginate/1`'s `next:` decision to."
      @spec has_next_page?(Ussd.Context.t()) :: boolean()
      def has_next_page?(context), do: current_page(context) < last_page(context)

      @doc "Whether there's a page before the current one to move `paginate/1`'s `previous:` decision to."
      @spec has_previous_page?(Ussd.Context.t()) :: boolean()
      def has_previous_page?(context), do: current_page(context) > 1

      @doc false
      def __page_key__, do: page_key()

      defp page_key, do: "page:#{inspect(__MODULE__)}"
    end
  end
end
