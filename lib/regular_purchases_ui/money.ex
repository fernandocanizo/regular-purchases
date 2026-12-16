defmodule RegularPurchasesUi.Money do
  @moduledoc """
  Money crosses between integer cents and text here, and nowhere else.

  S8 stores every amount as `amount_cents`, an integer, because SQLite's
  NUMERIC affinity silently rewrites exact decimal text — `'500.00'` comes back
  as the integer `500`, and `sum('0.10','0.20')` comes back as
  `0.30000000000000004` (measured, see `sqlite_affinity_test.exs`). The spec
  therefore puts conversion "only at the UI boundary", and this module is that
  boundary. Nothing here produces a float at any point: parsing works on the
  digit strings either side of the decimal separator.

  ## Reading what someone typed

  Two rules decide every input, and they are the reason this module exists
  rather than a `String.to_float/1` call.

  **Which separator is the decimal point:**

  > A **final** separator followed by one or two digits is the decimal point.
  > A final separator followed by exactly three digits is a thousands
  > separator — unless an earlier separator used a *different* character, in
  > which case the final one is the decimal point and three digits after it is
  > one too many.

  **And the whole-number part has to be grouped properly:** either plain digits
  with no separators at all, or 1–3 digits followed by groups of exactly three,
  all using the same character. `1.234,56` and `1,234.56` pass; `1.2.3`,
  `12.50.3` and `1234.567` do not.

  Both `.` and `,` are accepted in either role. That is not sloppiness: an
  Android decimal keyboard offers whichever separator the system locale
  prefers, and someone entering a price from a receipt will type whatever is
  printed on it. `12,50` and `12.50` are both twelve-fifty; `12.500` and
  `12,500` are both twelve thousand five hundred.

  Everything else is refused rather than guessed at: more than two decimals
  (cents are the smallest unit there is), a negative amount, a trailing
  separator, and any grouping that does not hold together. The second rule was
  added after the first version read `1.2.3` as `12,30` — a typo saved as a
  price, silently, which is the one failure a price field must not have.

  ## Writing it back out

  `format/1` uses the Argentine convention — `1.234.567,89` — because that is
  where the phone is. It is one line to change (`@group` and `@decimal`), and
  `parse/1` accepts both conventions whichever way this is set, so flipping it
  cannot break round-tripping.

  An empty field means *no price yet*, not zero. S4 is explicit that a price
  may be filled in later, and `nil` is what keeps that purchase on the missing
  prices screen; zero would claim the thing was free.
  """

  @group "."
  @decimal ","
  @cents_per_unit 100

  @doc """
  Read a typed amount as whole cents.

  Returns `{:ok, cents}`, `{:ok, nil}` for an empty field, or `:error`.
  """
  @spec parse(String.t() | nil) :: {:ok, non_neg_integer() | nil} | :error
  def parse(nil), do: {:ok, nil}

  def parse(text) when is_binary(text) do
    # Only the edges are trimmed. A space *between* digits is a fumbled entry,
    # not a thousands separator, and joining "1 2" into 12 would save a wrong
    # price silently — the one failure mode a price field must not have.
    case text |> String.replace("$", "") |> String.trim() do
      "" -> {:ok, nil}
      stripped -> parse_stripped(stripped)
    end
  end

  @doc """
  Render cents for display, or `""` when there is no price yet.
  """
  @spec format(integer() | nil) :: String.t()
  def format(nil), do: ""

  def format(cents) when is_integer(cents) do
    units = div(abs(cents), @cents_per_unit)
    sub = rem(abs(cents), @cents_per_unit)
    sign = if cents < 0, do: "-", else: ""

    sign <>
      group_digits(Integer.to_string(units)) <>
      @decimal <> String.pad_leading(Integer.to_string(sub), 2, "0")
  end

  # ── parsing ────────────────────────────────────────────────────────────────

  defp parse_stripped(text) do
    if Regex.match?(~r/\A\d*(?:[.,]\d+)*\z/, text) and text != "" do
      split_on_last_separator(text)
    else
      :error
    end
  end

  # The regex above has already proved the string is digits and separators, with
  # no two separators adjacent and none trailing. All that is left is to decide
  # whether the last separator is a decimal point or a thousands mark.
  defp split_on_last_separator(text) do
    case Regex.run(~r/\A(.*)([.,])(\d+)\z/, text) do
      nil -> whole_units(text)
      [_, head, _sep, tail] when byte_size(tail) <= 2 -> combine(head, tail)
      [_, head, sep, tail] when byte_size(tail) == 3 -> three_digit_tail(text, head, sep)
      _more_than_three -> :error
    end
  end

  # Three digits after the final separator are ambiguous on their own. An
  # earlier separator settles it: if it is a different character, the two are
  # playing different roles, so the final one is the decimal point — and three
  # digits after a decimal point is one too many. "1.234,567" is a typo, not a
  # million and a quarter.
  defp three_digit_tail(text, head, sep) do
    case grouping_separator(head) do
      nil -> whole_units(text)
      ^sep -> whole_units(text)
      _different_character -> :error
    end
  end

  defp grouping_separator(head) do
    head |> String.graphemes() |> Enum.find(&(&1 in [".", ","]))
  end

  # A whole number, grouped or not: either plain digits, or 1-3 digits followed
  # by groups of exactly three, all with the same separator.
  defp whole_units(text) do
    with {:ok, digits} <- whole_digits(text) do
      {:ok, digits * @cents_per_unit}
    end
  end

  defp combine(head, tail) do
    with {:ok, digits} <- whole_digits(head) do
      sub = tail |> String.pad_trailing(2, "0") |> String.to_integer()

      {:ok, digits * @cents_per_unit + sub}
    end
  end

  # An empty head is the ".5" case: no whole part at all, which is zero units.
  defp whole_digits(""), do: {:ok, 0}

  defp whole_digits(text) do
    cond do
      Regex.match?(~r/\A\d+\z/, text) -> {:ok, String.to_integer(text)}
      Regex.match?(~r/\A\d{1,3}(\.\d{3})+\z/, text) -> {:ok, ungrouped(text)}
      Regex.match?(~r/\A\d{1,3}(,\d{3})+\z/, text) -> {:ok, ungrouped(text)}
      true -> :error
    end
  end

  # Thousands separators carry no value, so they come out before the digits are
  # read.
  defp ungrouped(text), do: text |> String.replace([".", ","], "") |> String.to_integer()

  # ── formatting ─────────────────────────────────────────────────────────────

  # Grouping runs back to front, because the groups are counted from the
  # decimal point: reverse, cut into threes, then reverse the whole thing.
  defp group_digits(digits) do
    digits
    |> String.reverse()
    |> String.graphemes()
    |> Enum.chunk_every(3)
    |> Enum.map_join(@group, &Enum.join/1)
    |> String.reverse()
  end
end
