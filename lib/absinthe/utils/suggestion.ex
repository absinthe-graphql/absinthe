defmodule Absinthe.Utils.Suggestion do
  @jaro_threshold 0.68

  @doc """
  Sort a list of suggestions by Jaro distance to a target string,
  supporting a cut-off threshold.
  """
  @spec sort_list([String.t()], String.t(), float) :: [String.t()]
  def sort_list(suggestions, target, threshold \\ @jaro_threshold)

  def sort_list(suggestions, target, threshold) do
    target_length = String.length(target)

    suggestions
    |> Enum.filter(&within_reach?(String.length(&1), target_length, threshold))
    |> Enum.map(fn s -> {s, String.jaro_distance(s, target)} end)
    |> Enum.filter(fn {_, x} -> x >= threshold end)
    |> Enum.sort_by(fn {_, x} -> x end)
    |> Enum.map(fn {s, _} -> s end)
  end

  # With `m` matches, Jaro similarity is `(m / a + m / b + (m - t) / m) / 3`,
  # and `m` is at most the shorter length, so it is at most
  # `(2 + shorter / longer) / 3`. A pair whose lengths are too far apart to
  # reach the threshold is skipped, and the time `String.jaro_distance/2` takes,
  # which grows with the product of the lengths, stays bounded by the length of
  # the suggestions however long the target is.
  defp within_reach?(length, length, _threshold), do: true

  defp within_reach?(length_a, length_b, threshold) do
    (2 + min(length_a, length_b) / max(length_a, length_b)) / 3 >= threshold
  end
end
