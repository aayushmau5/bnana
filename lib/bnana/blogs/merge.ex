defmodule Bnana.Blogs.Merge do
  @moduledoc "Conservative three-way merge against the last shared Markdown snapshot."

  def content(base, local, remote) do
    with {:ok, title} <- merge(base.title, local.title, remote.title),
         {:ok, body} <- merge(base.body, local.body, remote.body) do
      {:ok, %{title: title, body: body}}
    end
  end

  defp merge(_, text, text), do: {:ok, text}
  defp merge(base, base, remote), do: {:ok, remote}
  defp merge(base, local, base), do: {:ok, local}

  # Represent each change by its smallest enclosing span. Overlap (including
  # insertions at the same position) is ambiguous, so keep separate copies.
  defp merge(base, local, remote) do
    [{start, stop, first}, {next, last, second}] =
      Enum.sort([span(base, local), span(base, remote)])

    if start == next or stop > next do
      :conflict
    else
      {:ok,
       binary_part(base, 0, start) <>
         first <>
         binary_part(base, stop, next - stop) <>
         second <> binary_part(base, last, byte_size(base) - last)}
    end
  end

  defp span(base, text) do
    start = :binary.longest_common_prefix([base, text])
    start = boundary(base, start, -1)

    tail =
      min(
        :binary.longest_common_suffix([base, text]),
        min(byte_size(base), byte_size(text)) - start
      )

    stop = boundary(base, byte_size(base) - tail, 1)
    {start, stop, binary_part(text, start, byte_size(text) - (byte_size(base) - stop) - start)}
  end

  defp boundary(text, pos, direction) do
    if pos < byte_size(text) and :binary.at(text, pos) in 128..191,
      do: boundary(text, pos + direction, direction),
      else: pos
  end
end
