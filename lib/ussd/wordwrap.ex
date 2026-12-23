defmodule Ussd.Wordwrap do
  @moduledoc """
  Splits long text into parts of at most `width` characters for `truncate/1`.

  Breaks at a space or a new line where it can, and keeps the other new lines, so the
  options of a menu stay on their own lines. A single word longer than `width` is cut.
  """

  @spec chunks(String.t(), pos_integer()) :: [String.t()]
  def chunks(content, width) when is_binary(content) and width > 0 do
    content |> String.trim() |> split(width, [])
  end

  defp split(rest, width, parts) do
    if String.length(rest) <= width do
      finish(rest, parts)
    else
      part = next_part(rest, width)
      rest = rest |> String.slice(String.length(part)..-1//1) |> String.trim_leading()

      split(rest, width, [part | parts])
    end
  end

  defp finish("", [_part | _parts] = parts), do: Enum.reverse(parts)
  defp finish(rest, parts), do: Enum.reverse([rest | parts])

  defp next_part(rest, width) do
    case Regex.run(~r/^(.*\S)\s/us, String.slice(rest, 0, width + 1)) do
      [_match, part] -> part
      nil -> String.slice(rest, 0, width)
    end
  end
end
