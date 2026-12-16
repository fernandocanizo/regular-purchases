defmodule RegularPurchases.Purchasing.ScheduleTest do
  @moduledoc """
  The spec (§4) names this function as the place every bug in this application
  will live, and lists the cases it must cover. Each `describe` below maps to
  one of those cases.
  """
  use ExUnit.Case, async: true

  alias RegularPurchases.Purchasing.Schedule

  defp item(attrs \\ []) do
    Enum.into(attrs, %{
      id: 1,
      name: "Thing",
      period_months: 1,
      schedule_kind: :consumable,
      anchor_period: ~D[2026-01-01],
      active: true
    })
  end

  defp bought(item_id, period), do: %{item_id: item_id, period: period}

  defp periods_for(lines, item_id) do
    lines |> Enum.filter(&(&1.item.id == item_id)) |> Enum.map(& &1.period)
  end

  describe "a fixed item never paid for many periods (S3, S5)" do
    test "produces one settleable line per unpaid period, arrears accumulating" do
      gas = item(id: 1, name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-09-01])

      lines = Schedule.outstanding([gas], [], ~D[2026-12-01])

      assert periods_for(lines, 1) == [
               ~D[2026-09-01],
               ~D[2026-10-01],
               ~D[2026-11-01],
               ~D[2026-12-01]
             ]
    end

    test "drops only the periods that were settled, keeping the rest as arrears" do
      gas = item(id: 1, name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-09-01])
      purchases = [bought(1, ~D[2026-09-01]), bought(1, ~D[2026-12-01])]

      lines = Schedule.outstanding([gas], purchases, ~D[2026-12-01])

      assert periods_for(lines, 1) == [~D[2026-10-01], ~D[2026-11-01]]
    end

    test "the spec's own example: December shows Gas — November and Gas — December" do
      gas = item(id: 1, name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-11-01])

      lines = Schedule.outstanding([gas], [], ~D[2026-12-01])

      assert periods_for(lines, 1) == [~D[2026-11-01], ~D[2026-12-01]]
    end
  end

  describe "period boundary crossings (S2)" do
    test "crosses December into January" do
      gas = item(id: 1, schedule_kind: :fixed, anchor_period: ~D[2026-12-01])

      lines = Schedule.outstanding([gas], [], ~D[2027-01-01])

      assert periods_for(lines, 1) == [~D[2026-12-01], ~D[2027-01-01]]
    end

    test "spans a multi-year gap without drifting" do
      gas = item(id: 1, schedule_kind: :fixed, anchor_period: ~D[2024-11-01])

      lines = Schedule.outstanding([gas], [], ~D[2027-02-01])

      periods = periods_for(lines, 1)

      # Nov 2024 through Feb 2027 inclusive is 28 months, with no month
      # repeated, skipped, or out of order across the two year boundaries.
      assert Enum.count(periods) == 28
      assert List.first(periods) == ~D[2024-11-01]
      assert List.last(periods) == ~D[2027-02-01]
      assert periods == Enum.uniq(periods)
      assert periods == Enum.sort_by(periods, &Date.to_gregorian_days/1)
      assert Enum.all?(periods, &(&1.day == 1))
    end

    test "a multi-month track lands on real calendar months across a year end" do
      insurance =
        item(id: 1, schedule_kind: :fixed, period_months: 3, anchor_period: ~D[2026-11-01])

      lines = Schedule.outstanding([insurance], [], ~D[2027-06-01])

      assert periods_for(lines, 1) == [~D[2026-11-01], ~D[2027-02-01], ~D[2027-05-01]]
    end
  end

  describe "a consumable bought early, late, and exactly on time (S3)" do
    test "never bought: one line at the anchor once the anchor is due" do
      omega =
        item(id: 1, name: "Omega3", schedule_kind: :consumable, anchor_period: ~D[2026-10-01])

      assert periods_for(Schedule.outstanding([omega], [], ~D[2026-12-01]), 1) == [~D[2026-10-01]]
    end

    test "never bought and the anchor is still in the future: no line" do
      omega = item(id: 1, schedule_kind: :consumable, anchor_period: ~D[2027-03-01])

      assert Schedule.outstanding([omega], [], ~D[2026-12-01]) == []
    end

    test "bought exactly on time: nothing is due yet" do
      omega = item(id: 1, schedule_kind: :consumable, anchor_period: ~D[2026-01-01])

      assert Schedule.outstanding([omega], [bought(1, ~D[2026-12-01])], ~D[2026-12-01]) == []
    end

    test "bought early: the clock re-anchors from the purchase, not from the anchor" do
      omega =
        item(id: 1, schedule_kind: :consumable, period_months: 2, anchor_period: ~D[2026-01-01])

      # Bought in November, so the next one is due in January, not December.
      assert Schedule.outstanding([omega], [bought(1, ~D[2026-11-01])], ~D[2026-12-01]) == []

      assert periods_for(
               Schedule.outstanding([omega], [bought(1, ~D[2026-11-01])], ~D[2027-01-01]),
               1
             ) ==
               [~D[2027-01-01]]
    end

    test "bought long ago: exactly one line, never arrears" do
      omega = item(id: 1, schedule_kind: :consumable, anchor_period: ~D[2020-01-01])

      lines = Schedule.outstanding([omega], [bought(1, ~D[2024-03-01])], ~D[2026-12-01])

      assert periods_for(lines, 1) == [~D[2024-04-01]]
    end

    test "only the most recent purchase sets the clock, whatever order they arrive in" do
      omega = item(id: 1, schedule_kind: :consumable, anchor_period: ~D[2026-01-01])

      purchases = [
        bought(1, ~D[2026-11-01]),
        bought(1, ~D[2026-03-01]),
        bought(1, ~D[2026-07-01])
      ]

      # November is the latest, so December is due. Had it taken the first or
      # the last element of the list instead, this would be April or August.
      for ordering <- [purchases, Enum.reverse(purchases), Enum.sort_by(purchases, & &1.period)] do
        assert periods_for(Schedule.outstanding([omega], ordering, ~D[2026-12-01]), 1) ==
                 [~D[2026-12-01]]
      end
    end

    test "a second purchase in the same period is allowed and changes nothing" do
      omega = item(id: 1, schedule_kind: :consumable, anchor_period: ~D[2026-01-01])
      purchases = [bought(1, ~D[2026-12-01]), bought(1, ~D[2026-12-01])]

      assert Schedule.outstanding([omega], purchases, ~D[2026-12-01]) == []
    end
  end

  describe "an item whose period changes after purchases exist (S1)" do
    test "a consumable re-derives from the last purchase under the new period" do
      omega =
        item(id: 1, schedule_kind: :consumable, period_months: 3, anchor_period: ~D[2026-01-01])

      # Last bought in October. Under the new 3-month period the next is January.
      assert Schedule.outstanding([omega], [bought(1, ~D[2026-10-01])], ~D[2026-12-01]) == []

      assert periods_for(
               Schedule.outstanding([omega], [bought(1, ~D[2026-10-01])], ~D[2027-01-01]),
               1
             ) ==
               [~D[2027-01-01]]
    end

    test "a fixed item keeps deriving its track from the anchor" do
      # The spec leaves open whether EDITING period_months should rewrite the
      # anchor. outstanding/3 only reads current state, so it reads the track
      # from the anchor as §4 describes, and a prior purchase off the new track
      # simply settles nothing on it.
      gas =
        item(id: 1, schedule_kind: :fixed, period_months: 2, anchor_period: ~D[2026-07-01])

      lines = Schedule.outstanding([gas], [bought(1, ~D[2026-08-01])], ~D[2026-12-01])

      assert periods_for(lines, 1) == [~D[2026-07-01], ~D[2026-09-01], ~D[2026-11-01]]
    end
  end

  describe "an inactive item with history (S3)" do
    test "produces no lines, and its purchases are left untouched" do
      retired = item(id: 1, schedule_kind: :fixed, anchor_period: ~D[2026-09-01], active: false)

      assert Schedule.outstanding([retired], [bought(1, ~D[2026-09-01])], ~D[2026-12-01]) == []
    end

    test "an inactive item does not suppress an active one" do
      retired = item(id: 1, schedule_kind: :fixed, anchor_period: ~D[2026-11-01], active: false)
      live = item(id: 2, schedule_kind: :fixed, anchor_period: ~D[2026-11-01], active: true)

      lines = Schedule.outstanding([retired, live], [], ~D[2026-12-01])

      assert Enum.map(lines, & &1.item.id) |> Enum.uniq() == [2]
    end
  end

  describe "ordering and shape" do
    test "lines are ordered by period, then by item id, so the screen is stable" do
      a = item(id: 2, name: "B", schedule_kind: :fixed, anchor_period: ~D[2026-11-01])
      b = item(id: 1, name: "A", schedule_kind: :fixed, anchor_period: ~D[2026-11-01])

      lines = Schedule.outstanding([a, b], [], ~D[2026-12-01])

      assert Enum.map(lines, &{&1.period, &1.item.id}) == [
               {~D[2026-11-01], 1},
               {~D[2026-11-01], 2},
               {~D[2026-12-01], 1},
               {~D[2026-12-01], 2}
             ]
    end

    test "each line carries the whole item, so the screen needs no second lookup" do
      gas = item(id: 1, name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-12-01])

      assert [%{item: ^gas, period: ~D[2026-12-01]}] =
               Schedule.outstanding([gas], [], ~D[2026-12-01])
    end

    test "no items means no lines" do
      assert Schedule.outstanding([], [], ~D[2026-12-01]) == []
    end

    test "a day other than the first is treated as its month (S2)" do
      gas = item(id: 1, schedule_kind: :fixed, anchor_period: ~D[2026-12-01])

      assert periods_for(Schedule.outstanding([gas], [], ~D[2026-12-23]), 1) == [~D[2026-12-01]]
    end

    test "another item's purchases never settle this item's periods" do
      gas = item(id: 1, schedule_kind: :fixed, anchor_period: ~D[2026-12-01])

      lines = Schedule.outstanding([gas], [bought(2, ~D[2026-12-01])], ~D[2026-12-01])

      assert periods_for(lines, 1) == [~D[2026-12-01]]
    end
  end

  describe "next_due/2" do
    test "a consumable never bought is due at its anchor" do
      omega = item(schedule_kind: :consumable, anchor_period: ~D[2026-10-01])

      assert Schedule.next_due(omega, []) == ~D[2026-10-01]
    end

    test "a consumable is next due one period after its last purchase" do
      omega =
        item(id: 1, schedule_kind: :consumable, period_months: 2, anchor_period: ~D[2026-01-01])

      assert Schedule.next_due(omega, [bought(1, ~D[2026-11-01])]) == ~D[2027-01-01]
    end

    test "a fixed item is next due at the first unsettled period on its track" do
      gas = item(id: 1, schedule_kind: :fixed, period_months: 1, anchor_period: ~D[2026-09-01])

      assert Schedule.next_due(gas, [bought(1, ~D[2026-09-01])]) == ~D[2026-10-01]
    end

    test "an inactive item is never due" do
      retired = item(schedule_kind: :consumable, anchor_period: ~D[2026-01-01], active: false)

      assert Schedule.next_due(retired, []) == nil
    end
  end
end
