defmodule RegularPurchases.TimestampsTest do
  @moduledoc """
  The app writes times according to the phone, not UTC (user directive,
  2026-12-16). The dates that carry meaning — `period` and `purchased_on` —
  were always the caller's local dates; this covers the bookkeeping timestamps
  Ecto generates.
  """
  use RegularPurchases.DataCase, async: false

  alias RegularPurchases.Clock
  alias RegularPurchases.Purchasing.Item

  defp insert_item! do
    Repo.insert!(
      Item.changeset(%Item{}, %{
        name: "Omega3",
        schedule_kind: :consumable,
        anchor_period: ~D[2026-12-01]
      })
    )
  end

  test "inserted_at is the local wall clock, not UTC" do
    before = Clock.local_now()
    item = insert_item!()
    later = Clock.local_now()

    assert NaiveDateTime.compare(item.inserted_at, before) in [:eq, :gt]
    assert NaiveDateTime.compare(item.inserted_at, later) in [:eq, :lt]
  end

  test "updated_at moves with the local clock too" do
    item = insert_item!()
    before = Clock.local_now()

    {:ok, updated} = Repo.update(Item.changeset(item, %{name: "Omega 3"}))

    assert NaiveDateTime.compare(updated.updated_at, before) in [:eq, :gt]
  end

  test "and it really differs from UTC where the machine has an offset" do
    offset = NaiveDateTime.diff(Clock.local_now(), NaiveDateTime.utc_now(), :second)

    if abs(offset) < 60 do
      # A machine running on UTC cannot tell the two apart; nothing to assert.
      assert true
    else
      item = insert_item!()
      drift = NaiveDateTime.diff(item.inserted_at, NaiveDateTime.utc_now(), :second)

      assert abs(drift) > 60,
             "inserted_at looks like UTC (#{item.inserted_at}) on a machine offset by #{offset}s"
    end
  end
end
