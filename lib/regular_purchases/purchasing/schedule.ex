defmodule RegularPurchases.Purchasing.Schedule do
  @moduledoc """
  The scheduling rule: which periods are still outstanding, for which items.

  Pure. No database access, no clock reads, no Mob, no Ecto. It takes data and
  returns data, which is what makes it testable with plain ExUnit on a laptop —
  and what lets it survive a framework change.

  A **period** is a `Date` pinned to the first of a month, so `2026-12` is
  `~D[2026-12-01]`. Arithmetic goes through `Date.shift/2`, which crosses year
  boundaries correctly; `yyyymm` integer arithmetic does not.

  Items and purchases are plain maps. Ecto schemas are structs with these keys,
  so they pass through unchanged, but nothing here depends on that:

    * item — `:id`, `:period_months`, `:schedule_kind`, `:anchor_period`, `:active`
    * purchase — `:item_id`, `:period`

  ## The two kinds

    * `:fixed` — an external schedule keeps running regardless of when you pay.
      Every period on the track `anchor, anchor + p, anchor + 2p, …` up to the
      month asked about is its own obligation, so unpaid periods accumulate as
      separate lines. December shows `Gas — November` and `Gas — December`.

    * `:consumable` — the clock restarts at purchase. The next one is due a
      period after the last purchase, or at the anchor if it has never been
      bought. There is never more than one outstanding line, however long ago
      it was last bought, so arrears cannot accumulate.

  "Settled" means *at least one* purchase exists for that period. Buying a
  second bottle in the same month is a real event worth recording, and it
  changes nothing here.

  ## Editing the period of a `:fixed` item

  Decided by the user on 2026-12-16: *"editing :fixed items re-derives from
  anchor period"*. The track is always walked from `anchor_period` using the
  item's *current* `period_months`, so changing the period rewrites history's
  shape rather than continuing from the last payment.

  The consequence is worth stating, because it surprises people: a quarterly
  bill anchored in January and paid in January and April, switched to monthly
  in June, immediately owes February, March, May and June. Those months were
  never on the quarterly track, so no purchase settles them. That is the
  honest answer — the bill was monthly all along and the app had it wrong —
  but it does mean editing the period of a `:fixed` item can conjure arrears.
  Moving `anchor_period` is the way to say "it only became monthly in June".

  `:consumable` is the opposite by construction: once a purchase exists the
  anchor is ignored and the next due month is derived from the last purchase,
  which is S3's re-anchoring.
  """

  @typedoc "An item with the fields this module reads."
  @type item :: %{
          :id => term(),
          :period_months => pos_integer(),
          :schedule_kind => :consumable | :fixed,
          :anchor_period => Date.t(),
          :active => boolean(),
          optional(atom()) => term()
        }

  @typedoc "A purchase with the fields this module reads."
  @type purchase :: %{:item_id => term(), :period => Date.t(), optional(atom()) => term()}

  @typedoc "One settleable thing: an item, and the period it owes."
  @type line :: %{item: item(), period: Date.t()}

  @doc """
  Every outstanding line as of `as_of`, ordered by period, then by item id.

  The order is deliberate rather than incidental: the pending screen renders
  this list directly, so arrears read oldest first and the list does not
  reshuffle between renders. Any day in `as_of` is treated as its month.

  Inactive items produce no lines; their purchase history is left untouched.
  """
  @spec outstanding([item()], [purchase()], Date.t()) :: [line()]
  def outstanding(items, purchases, as_of) when is_list(items) and is_list(purchases) do
    as_of_month = month(as_of)
    periods_by_item = Enum.group_by(purchases, & &1.item_id, &month(&1.period))

    items
    |> Enum.filter(& &1.active)
    |> Enum.flat_map(fn item ->
      item
      |> due_periods(Map.get(periods_by_item, item.id, []), as_of_month)
      |> Enum.map(&%{item: item, period: &1})
    end)
    |> Enum.sort_by(&{Date.to_gregorian_days(&1.period), &1.item.id})
  end

  @doc """
  The next period this item owes, or `nil` if it owes none.

  For a `:consumable` this is a period after the last purchase, whether or not
  that month has arrived yet — so it answers "when is this next due", not "is
  this due now". For a `:fixed` item it is the earliest period on its track
  with no purchase against it, which is the oldest arrear when it is behind.

  An inactive item is never due.
  """
  @spec next_due(item(), [purchase()]) :: Date.t() | nil
  def next_due(%{active: false}, _purchases), do: nil

  def next_due(item, purchases) when is_list(purchases) do
    periods =
      purchases
      |> Enum.filter(&(&1.item_id == item.id))
      |> Enum.map(&month(&1.period))

    case item.schedule_kind do
      :consumable ->
        consumable_next_due(item, periods)

      :fixed ->
        settled = MapSet.new(periods)

        item
        |> track()
        |> Enum.find(&(not MapSet.member?(settled, &1)))
    end
  end

  # ── due periods per kind ───────────────────────────────────────────────────

  defp due_periods(%{schedule_kind: :fixed} = item, periods, as_of_month) do
    settled = MapSet.new(periods)

    item
    |> track()
    |> Enum.take_while(&(Date.compare(&1, as_of_month) != :gt))
    |> Enum.reject(&MapSet.member?(settled, &1))
  end

  defp due_periods(%{schedule_kind: :consumable} = item, periods, as_of_month) do
    next = consumable_next_due(item, periods)

    if Date.compare(next, as_of_month) == :gt, do: [], else: [next]
  end

  # Only the most recent purchase sets a consumable's clock, whatever order the
  # purchases arrive in.
  defp consumable_next_due(item, []), do: month(item.anchor_period)

  defp consumable_next_due(item, periods) do
    periods
    |> Enum.max_by(&Date.to_gregorian_days/1)
    |> Date.shift(month: period_months(item))
  end

  # The infinite schedule a :fixed item sits on. Callers bound it; `next_due/2`
  # bounds it by finding the first unsettled period, which terminates because
  # the settled set is finite.
  defp track(item) do
    months = period_months(item)

    item.anchor_period
    |> month()
    |> Stream.iterate(&Date.shift(&1, month: months))
  end

  defp period_months(%{period_months: months}) when is_integer(months) and months >= 1, do: months

  defp period_months(%{period_months: months, id: id}) do
    raise ArgumentError,
          "item #{inspect(id)} has period_months #{inspect(months)}; " <>
            "a period must be a whole number of months, at least 1"
  end

  defp month(%Date{} = date), do: Date.beginning_of_month(date)
end
