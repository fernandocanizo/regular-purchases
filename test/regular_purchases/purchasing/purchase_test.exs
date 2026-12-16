defmodule RegularPurchases.Purchasing.PurchaseTest do
  use RegularPurchases.DataCase, async: false

  alias RegularPurchases.Purchasing.Item
  alias RegularPurchases.Purchasing.Purchase

  defp item! do
    Repo.insert!(
      Item.changeset(%Item{}, %{
        name: "Gas",
        schedule_kind: :fixed,
        anchor_period: ~D[2026-11-01]
      })
    )
  end

  defp valid_attrs(item, extra \\ %{}) do
    Map.merge(%{item_id: item.id, period: ~D[2026-12-01], purchased_on: ~D[2026-12-16]}, extra)
  end

  test "a purchase needs an item, a period and a purchase date" do
    errors = errors_on(Purchase.changeset(%Purchase{}, %{}))

    assert %{item_id: ["can't be blank"], period: ["can't be blank"]} = errors
    assert %{purchased_on: ["can't be blank"]} = errors
  end

  test "the amount is optional, because ticking is the record (S4)" do
    assert {:ok, %{amount_cents: nil}} =
             Repo.insert(Purchase.changeset(%Purchase{}, valid_attrs(item!())))
  end

  test "a missing amount stays distinguishable from a zero amount (S4)" do
    item = item!()

    {:ok, unpriced} = Repo.insert(Purchase.changeset(%Purchase{}, valid_attrs(item)))

    {:ok, free} =
      Repo.insert(Purchase.changeset(%Purchase{}, valid_attrs(item, %{amount_cents: 0})))

    assert unpriced.amount_cents == nil
    assert free.amount_cents == 0
    assert Repo.aggregate(from(p in Purchase, where: is_nil(p.amount_cents)), :count) == 1
  end

  test "the amount is whole cents (S8)" do
    item = item!()

    assert {:ok, %{amount_cents: 12_345}} =
             Repo.insert(
               Purchase.changeset(%Purchase{}, valid_attrs(item, %{amount_cents: 12_345}))
             )

    assert %{amount_cents: ["is invalid"]} =
             errors_on(
               Purchase.changeset(%Purchase{}, valid_attrs(item, %{amount_cents: 123.45}))
             )
  end

  test "a negative amount is rejected" do
    item = item!()

    assert %{amount_cents: ["must be greater than or equal to 0"]} =
             errors_on(Purchase.changeset(%Purchase{}, valid_attrs(item, %{amount_cents: -1})))
  end

  test "period is normalised to the first of its month, purchased_on is not (S2)" do
    item = item!()

    changeset =
      Purchase.changeset(
        %Purchase{},
        valid_attrs(item, %{period: ~D[2026-12-23], purchased_on: ~D[2026-12-23]})
      )

    assert {:ok, purchase} = Repo.insert(changeset)
    assert purchase.period == ~D[2026-12-01]
    assert purchase.purchased_on == ~D[2026-12-23]
  end

  test "two purchases in the same period are allowed, by design" do
    item = item!()

    # The spec is explicit: paying a bill twice, or buying a second bottle in
    # the same month, are real events worth recording. No unique constraint.
    assert {:ok, _} = Repo.insert(Purchase.changeset(%Purchase{}, valid_attrs(item)))
    assert {:ok, _} = Repo.insert(Purchase.changeset(%Purchase{}, valid_attrs(item)))

    assert Repo.aggregate(Purchase, :count) == 2
  end

  test "a purchase for an item that does not exist is rejected by the database" do
    changeset =
      Purchase.changeset(%Purchase{}, %{
        item_id: 123_456,
        period: ~D[2026-12-01],
        purchased_on: ~D[2026-12-16]
      })

    # The foreign key IS enforced, but SQLite's error carries no constraint
    # name, so ecto_sqlite3 reports nil and Ecto cannot turn it into a
    # changeset error. It raises. See the note in Purchase's moduledoc.
    assert_raise Ecto.ConstraintError, fn -> Repo.insert(changeset) end
  end
end
