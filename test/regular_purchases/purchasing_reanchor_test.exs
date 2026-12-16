defmodule RegularPurchases.PurchasingReanchorTest do
  @moduledoc """
  Pins the user's decision of 2026-12-16: editing `period_months` on a `:fixed`
  item re-derives the track from `anchor_period`, never from the last purchase.

  Verbatim: *"editing :fixed items re-derives from anchor period"*.

  `Schedule.track/1` already walks from the anchor, so this is a characterisation
  test rather than a change — and that is exactly why it is worth having. The
  behaviour is now a decision rather than an accident, and a future refactor that
  starts the track from the last purchase has to break this test to do it.
  """
  use RegularPurchases.DataCase, async: false

  alias RegularPurchases.Purchasing

  defp fixed_item!(attrs) do
    {:ok, item} =
      Purchasing.create_item(
        Map.merge(%{name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-01-01]}, attrs)
      )

    item
  end

  defp settle!(item, period) do
    {:ok, _} = Purchasing.settle(%{item: item, period: period}, Date.add(period, 3))
  end

  describe "editing period_months on a :fixed item" do
    test "re-derives the whole track from the anchor, exposing skipped periods" do
      item = fixed_item!(%{period_months: 3})

      # On the quarterly track (Jan, Apr, Jul, …) both obligations are settled.
      settle!(item, ~D[2026-01-01])
      settle!(item, ~D[2026-04-01])
      assert Purchasing.outstanding(~D[2026-06-15]) == []

      {:ok, item} = Purchasing.update_item(item, %{period_months: 1})

      # The track is now every month from the anchor. February, March and May
      # were never on the quarterly track, so they surface as arrears — the
      # bill was always monthly, the app simply did not know it yet.
      periods = Enum.map(Purchasing.outstanding(~D[2026-06-15]), & &1.period)

      assert periods == [~D[2026-02-01], ~D[2026-03-01], ~D[2026-05-01], ~D[2026-06-01]]
      assert item.anchor_period == ~D[2026-01-01]
    end

    test "widening the period drops the months that leave the track" do
      item = fixed_item!(%{period_months: 1})
      settle!(item, ~D[2026-01-01])

      assert Enum.map(Purchasing.outstanding(~D[2026-05-15]), & &1.period) == [
               ~D[2026-02-01],
               ~D[2026-03-01],
               ~D[2026-04-01],
               ~D[2026-05-01]
             ]

      {:ok, _} = Purchasing.update_item(item, %{period_months: 4})

      # Jan was paid; the next quarter-of-four lands on May.
      assert Enum.map(Purchasing.outstanding(~D[2026-05-15]), & &1.period) == [~D[2026-05-01]]
    end

    test "moving the anchor moves the track with it" do
      item = fixed_item!(%{period_months: 1, anchor_period: ~D[2026-01-01]})

      {:ok, _} = Purchasing.update_item(item, %{anchor_period: ~D[2026-04-01]})

      assert Enum.map(Purchasing.outstanding(~D[2026-05-15]), & &1.period) == [
               ~D[2026-04-01],
               ~D[2026-05-01]
             ]
    end
  end

  describe "editing period_months on a :consumable item" do
    test "re-derives from the last purchase, not the anchor" do
      {:ok, item} =
        Purchasing.create_item(%{
          name: "Omega3",
          schedule_kind: :consumable,
          anchor_period: ~D[2026-01-01],
          period_months: 1
        })

      settle!(item, ~D[2026-03-01])

      {:ok, item} = Purchasing.update_item(item, %{period_months: 3})

      # March + 3 months = June, so nothing is owed in May. The anchor is
      # ignored once a purchase exists: that is S3's re-anchoring, and it is
      # the opposite of the :fixed rule above.
      assert Purchasing.outstanding(~D[2026-05-15]) == []
      assert Purchasing.outstanding(~D[2026-06-15]) |> Enum.map(& &1.period) == [~D[2026-06-01]]
      assert item.anchor_period == ~D[2026-01-01]
    end
  end
end
