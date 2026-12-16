defmodule RegularPurchases.PurchasingHistoryTest do
  use RegularPurchases.DataCase, async: false

  alias RegularPurchases.Purchasing
  alias RegularPurchases.Purchasing.Purchase

  defp item!(name, attrs \\ %{}) do
    {:ok, item} =
      Purchasing.create_item(
        Map.merge(
          %{name: name, schedule_kind: :consumable, anchor_period: ~D[2026-01-01]},
          Map.new(attrs)
        )
      )

    item
  end

  defp settle!(item, period, opts \\ []) do
    {:ok, purchase} = Purchasing.settle(%{item: item, period: period}, Date.add(period, 5), opts)
    purchase
  end

  describe "history/1" do
    test "returns purchases newest period first" do
      item = item!("Omega3")
      settle!(item, ~D[2026-10-01])
      settle!(item, ~D[2026-12-01])
      settle!(item, ~D[2026-11-01])

      assert Enum.map(Purchasing.history(), & &1.period) == [
               ~D[2026-12-01],
               ~D[2026-11-01],
               ~D[2026-10-01]
             ]
    end

    test "preloads the item and its place, so the list can name what was bought" do
      {:ok, category} = Purchasing.create_category(%{name: "Farmacy"})
      item = item!("Omega3", %{category_id: category.id})
      settle!(item, ~D[2026-12-01])

      assert [%{item: %{name: "Omega3", category: %{name: "Farmacy"}}}] = Purchasing.history()
    end

    test "includes purchases of retired items, because history is history" do
      item = item!("Walnuts")
      settle!(item, ~D[2026-12-01])
      {:ok, _} = Purchasing.retire_item(item)

      assert [%{item: %{name: "Walnuts"}}] = Purchasing.history()
    end

    test "limits how much is loaded, so a long history does not arrive at once" do
      item = item!("Omega3")
      for m <- 1..6, do: settle!(item, Date.new!(2026, m, 1))

      assert Enum.map(Purchasing.history(limit: 2), & &1.period) == [
               ~D[2026-06-01],
               ~D[2026-05-01]
             ]
    end

    test "offsets, so the next page continues where the last one stopped" do
      item = item!("Omega3")
      for m <- 1..6, do: settle!(item, Date.new!(2026, m, 1))

      assert Enum.map(Purchasing.history(limit: 2, offset: 2), & &1.period) == [
               ~D[2026-04-01],
               ~D[2026-03-01]
             ]
    end

    test "orders two purchases of the same period predictably" do
      item = item!("Omega3")
      first = settle!(item, ~D[2026-12-01])
      second = settle!(item, ~D[2026-12-01])

      assert Enum.map(Purchasing.history(), & &1.id) == [second.id, first.id]
    end
  end

  describe "delete_purchase/1" do
    test "removes the record, which is how a mistaken tick is undone" do
      item = item!("Omega3")
      purchase = settle!(item, ~D[2026-12-01])

      assert {:ok, _} = Purchasing.delete_purchase(purchase)
      assert Repo.all(Purchase) == []
    end

    test "the period becomes outstanding again" do
      item = item!("Omega3", %{anchor_period: ~D[2026-12-01]})
      purchase = settle!(item, ~D[2026-12-01])

      assert Purchasing.outstanding(~D[2026-12-16]) == []

      {:ok, _} = Purchasing.delete_purchase(purchase)

      assert [%{period: ~D[2026-12-01]}] = Purchasing.outstanding(~D[2026-12-16])
    end

    test "leaves the item alone" do
      item = item!("Omega3")
      purchase = settle!(item, ~D[2026-12-01])

      {:ok, _} = Purchasing.delete_purchase(purchase)

      assert Purchasing.get_item(item.id)
    end
  end

  describe "period_total/1" do
    test "adds the cents of one period, ignoring the ones with no price" do
      item = item!("Omega3")
      settle!(item, ~D[2026-12-01], amount_cents: 1250)
      settle!(item, ~D[2026-12-01], amount_cents: 750)
      settle!(item, ~D[2026-12-01])
      settle!(item, ~D[2026-11-01], amount_cents: 9999)

      assert Purchasing.period_total(~D[2026-12-01]) == 2000
    end

    test "is zero for a period with nothing in it" do
      assert Purchasing.period_total(~D[2026-12-01]) == 0
    end

    test "is zero rather than nil when no purchase in the period has a price" do
      item = item!("Omega3")
      settle!(item, ~D[2026-12-01])

      assert Purchasing.period_total(~D[2026-12-01]) == 0
    end
  end
end
