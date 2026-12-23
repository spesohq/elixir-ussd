defmodule Ussd.Menu do
  @moduledoc """
  A fluent builder for the text a `Ussd.State` renders back to the caller.

  Build one with `build/0` and grow it with the pipe operator:

      Ussd.Menu.build()
      |> Ussd.Menu.text("Welcome")
      |> Ussd.Menu.line("Select an option")
      |> Ussd.Menu.listing(["Airtime", "Data Bundle"])

  Implements `String.Chars`, so a menu can be interpolated or passed anywhere a
  string is expected.
  """

  alias Ussd.Exceptions.NoGettextBackendConfiguredError

  defstruct content: ""

  @type t :: %__MODULE__{content: String.t()}

  @doc "Starts an empty menu."
  @spec build() :: t()
  def build, do: %__MODULE__{}

  @doc "Appends raw text with no trailing newline."
  @spec text(t(), String.t()) :: t()
  def text(%__MODULE__{} = menu, text) when is_binary(text) do
    %{menu | content: menu.content <> text}
  end

  @doc "Appends text followed by a newline."
  @spec line(t(), String.t()) :: t()
  def line(%__MODULE__{} = menu, text) when is_binary(text) do
    text(menu, text <> "\n")
  end

  @doc "Appends `key` translated via the configured Gettext backend (see `trans/4`)."
  @spec trans(t(), String.t(), map(), String.t() | nil) :: t()
  def trans(%__MODULE__{} = menu, key, bindings \\ %{}, locale \\ nil) do
    text(menu, translate(key, bindings, locale))
  end

  @doc "Like `trans/4`, but followed by a newline - the translated counterpart to `line/2`."
  @spec trans_line(t(), String.t(), map(), String.t() | nil) :: t()
  def trans_line(%__MODULE__{} = menu, key, bindings \\ %{}, locale \\ nil) do
    line(menu, translate(key, bindings, locale))
  end

  @doc "Appends `times` blank lines (default 1)."
  @spec line_break(t(), pos_integer()) :: t()
  def line_break(%__MODULE__{} = menu, times \\ 1) when times > 0 do
    text(menu, String.duplicate("\n", times))
  end

  @doc """
  Appends a numbered listing of `items`.

  Options:

    * `:numbering` - `(index :: non_neg_integer() -> String.Chars.t())`, defaults to `&(&1 + 1)`
    * `:spacer` - separates the number from the item, defaults to `"."`
    * `:divider` - separates items, defaults to `"\\n"`
    * `:page` / `:per_page` - slice `items` before rendering, like Laravel's paginated listings
  """
  @spec listing(t(), [String.Chars.t()], keyword()) :: t()
  def listing(%__MODULE__{} = menu, items, opts \\ []) when is_list(items) do
    numbering = Keyword.get(opts, :numbering, &(&1 + 1))
    spacer = Keyword.get(opts, :spacer, ".")
    divider = Keyword.get(opts, :divider, "\n")
    page = Keyword.get(opts, :page, 1)
    per_page = Keyword.get(opts, :per_page)

    offset = max(0, (page - 1) * (per_page || 0))

    sliced =
      items
      |> Enum.drop(offset)
      |> then(fn items -> if per_page, do: Enum.take(items, per_page), else: items end)

    rendered =
      sliced
      |> Enum.with_index(offset)
      |> Enum.map_join("", fn {item, index} -> "#{numbering.(index)}#{spacer}#{item}#{divider}" end)

    text(menu, rendered)
  end

  @doc ~S"""
  Appends `:io_lib.format/2`-formatted text, e.g. `format(menu, "Balance: ~s", ["GHS 10"])`.
  """
  @spec format(t(), String.t() | charlist(), [term()]) :: t()
  def format(%__MODULE__{} = menu, format, args \\ []) do
    text(menu, format |> to_string() |> unicode_format() |> to_charlist() |> :io_lib.format(args) |> IO.chardata_to_string())
  end

  # Erlang reads text given to ~s as Latin-1, which breaks accents. ~ts reads it as Unicode.
  defp unicode_format(format) do
    Regex.replace(~r/~~|~(-?(?:\d+|\*)?(?:\.(?:\d+|\*)?(?:\..)?)?)s/us, format, fn
      "~~", _modifiers -> "~~"
      _match, modifiers -> "~#{modifiers}ts"
    end)
  end

  @doc "Appends another menu's content, or the menu built by a `(menu -> menu)` function."
  @spec append(t(), t() | (t() -> t())) :: t()
  def append(%__MODULE__{} = menu, fun) when is_function(fun, 1) do
    append(menu, fun.(build()))
  end

  def append(%__MODULE__{} = menu, %__MODULE__{} = other) do
    %{menu | content: menu.content <> other.content}
  end

  @doc "Prepends another menu's content, or the menu built by a `(menu -> menu)` function."
  @spec prepend(t(), t() | (t() -> t())) :: t()
  def prepend(%__MODULE__{} = menu, fun) when is_function(fun, 1) do
    prepend(menu, fun.(build()))
  end

  def prepend(%__MODULE__{} = menu, %__MODULE__{} = other) do
    %{menu | content: other.content <> menu.content}
  end

  defp translate(key, bindings, locale) do
    backend = Application.get_env(:ussd, :gettext_backend)

    unless backend && Code.ensure_loaded?(Gettext) do
      raise NoGettextBackendConfiguredError
    end

    if locale do
      Gettext.with_locale(backend, locale, fn -> Gettext.gettext(backend, key, bindings) end)
    else
      Gettext.gettext(backend, key, bindings)
    end
  end

  defimpl String.Chars do
    def to_string(%Ussd.Menu{content: content}), do: content
  end
end
