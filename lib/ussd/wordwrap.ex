defmodule Ussd.Wordwrap do
  @moduledoc """
  Splits long text into `width`-wide chunks for `truncate/1`.

  Not a byte-for-byte port of PHP's `wordwrap()` - this treats every run of
  whitespace (including newlines) as breakable, then greedily packs words back into
  lines up to `width` characters, hard-splitting any single word longer than `width`.
  """

  @spec chunks(String.t(), pos_integer()) :: [String.t()]
  def chunks(content, width) when is_binary(content) and width > 0 do
    content
    |> String.split(~r/\s+/, trim: true)
    |> Enum.flat_map(&split_long_word(&1, width))
    |> pack_lines(width)
  end

  defp split_long_word(word, width) do
    if String.length(word) <= width do
      [word]
    else
      word
      |> String.to_charlist()
      |> Enum.chunk_every(width)
      |> Enum.map(&List.to_string/1)
    end
  end

  defp pack_lines(words, width) do
    {lines, current} =
      Enum.reduce(words, {[], ""}, fn word, {lines, current} ->
        cond do
          current == "" ->
            {lines, word}

          String.length(current) + 1 + String.length(word) <= width ->
            {lines, current <> " " <> word}

          true ->
            {[current | lines], word}
        end
      end)

    case Enum.reverse(if current == "", do: lines, else: [current | lines]) do
      [] -> [""]
      lines -> lines
    end
  end
end
