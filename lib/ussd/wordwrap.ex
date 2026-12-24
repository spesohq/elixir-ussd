defmodule Ussd.Wordwrap do
  @moduledoc """
  Splits long text into parts of at most `width` characters for `truncate/1`.

  A line that fits in one part is never cut, so the options of a menu stay whole. A longer
  line breaks at a space, and a single word longer than `width` is cut.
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
      rest = rest |> drop_prefix(part) |> String.trim_leading()

      split(rest, width, [part | parts])
    end
  end

  defp finish("", [_part | _parts] = parts), do: Enum.reverse(parts)
  defp finish(rest, parts), do: Enum.reverse([rest | parts])

  defp next_part(rest, width) do
    head = String.slice(rest, 0, width + 1)

    whole_lines(rest, head, width) || whole_words(head) || String.slice(rest, 0, width)
  end

  # Returns nil when the next line is too long for any part, so it has to be cut anyway.
  defp whole_lines(rest, head, width) do
    with [_match, lines] <- Regex.run(~r/^(.*)\n/us, head),
         [next_line | _later] = rest |> drop_prefix(lines <> "\n") |> String.split("\n", parts: 2),
         true <- String.length(String.trim(next_line)) <= width do
      String.trim_trailing(lines)
    else
      _cut -> nil
    end
  end

  defp whole_words(head) do
    with [_match, part] <- Regex.run(~r/^(.*\S)\s/us, head), do: part
  end

  defp drop_prefix(text, prefix) do
    binary_part(text, byte_size(prefix), byte_size(text) - byte_size(prefix))
  end
end
