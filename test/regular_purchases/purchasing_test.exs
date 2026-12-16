defmodule RegularPurchases.PurchasingTest do
  use RegularPurchases.DataCase, async: false

  alias RegularPurchases.Purchasing
  alias RegularPurchases.Purchasing.Category
  alias RegularPurchases.Purchasing.Item
  alias RegularPurchases.Purchasing.Purchase

  defp item!(attrs) do
    defaults = %{name: "Thing", schedule_kind: :consumable, anchor_period: ~D[2026-12-01]}
    Repo.insert!(Item.changeset(%Item{}, Map.merge(defaults, Map.new(attrs))))
  end

  describe "outstanding/2" do
    test "returns the lines the scheduling rule produces, from stored rows" do
      gas = item!(name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-11-01])

      lines = Purchasing.outstanding(~D[2026-12-01])

      assert Enum.map(lines, &{&1.item.id, &1.period}) == [
               {gas.id, ~D[2026-11-01]},
               {gas.id, ~D[2026-12-01]}
             ]
    end

    test "ignores retired items" do
      item!(name: "Retired", schedule_kind: :fixed, anchor_period: ~D[2026-11-01], active: false)

      assert Purchasing.outstanding(~D[2026-12-01]) == []
    end

    test "preloads the category, so the filter chips need no second query (S6)" do
      farmacy = Repo.insert!(Category.changeset(%Category{}, %{name: "Farmacy"}))
      item!(name: "Omega3", category_id: farmacy.id)

      assert [%{item: %{category: %Category{name: "Farmacy"}}}] =
               Purchasing.outstanding(~D[2026-12-01])
    end

    test "can be narrowed to one category (S6)" do
      farmacy = Repo.insert!(Category.changeset(%Category{}, %{name: "Farmacy"}))
      item!(name: "Omega3", category_id: farmacy.id)
      item!(name: "Walnuts")

      assert [%{item: %{name: "Omega3"}}] =
               Purchasing.outstanding(~D[2026-12-01], category_id: farmacy.id)
    end

    test "can be narrowed to the things with no category (S6)" do
      farmacy = Repo.insert!(Category.changeset(%Category{}, %{name: "Farmacy"}))
      item!(name: "Omega3", category_id: farmacy.id)
      item!(name: "Walnuts")

      assert [%{item: %{name: "Walnuts"}}] =
               Purchasing.outstanding(~D[2026-12-01], category_id: :none)
    end
  end

  describe "settle/3" do
    test "a fixed line settles the period named on the line, not today's month (S5)" do
      gas = item!(name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-11-01])
      [november, _december] = Purchasing.outstanding(~D[2026-12-01])

      assert {:ok, purchase} = Purchasing.settle(november, ~D[2026-12-16])

      assert purchase.item_id == gas.id
      assert purchase.period == ~D[2026-11-01]
      assert purchase.purchased_on == ~D[2026-12-16]
      assert purchase.amount_cents == nil
    end

    test "a consumable settles the month it was actually bought in, re-anchoring (S3)" do
      omega = item!(name: "Omega3", anchor_period: ~D[2026-09-01])
      [line] = Purchasing.outstanding(~D[2026-12-16])

      # The line is due since September, but the spend lands in December.
      assert line.period == ~D[2026-09-01]
      assert {:ok, purchase} = Purchasing.settle(line, ~D[2026-12-16])
      assert purchase.item_id == omega.id
      assert purchase.period == ~D[2026-12-01]
    end

    test "records an amount when one is given (S4)" do
      item!(name: "Omega3")
      [line] = Purchasing.outstanding(~D[2026-12-16])

      assert {:ok, %{amount_cents: 12_345}} =
               Purchasing.settle(line, ~D[2026-12-16], amount_cents: 12_345)
    end

    test "accepts a note" do
      item!(name: "Omega3")
      [line] = Purchasing.outstanding(~D[2026-12-16])

      assert {:ok, %{note: "big jar"}} =
               Purchasing.settle(line, ~D[2026-12-16], note: "big jar")
    end

    test "the settled line is gone from the next outstanding call" do
      item!(name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-11-01])
      [november, december] = Purchasing.outstanding(~D[2026-12-01])

      {:ok, _} = Purchasing.settle(november, ~D[2026-12-16])

      assert Enum.map(Purchasing.outstanding(~D[2026-12-01]), & &1.period) == [december.period]
    end

    test "settling a consumable twice in one month is allowed and records both" do
      item!(name: "Omega3")
      [line] = Purchasing.outstanding(~D[2026-12-16])

      assert {:ok, _} = Purchasing.settle(line, ~D[2026-12-16])
      assert {:ok, _} = Purchasing.settle(line, ~D[2026-12-20])
      assert Repo.aggregate(Purchase, :count) == 2
    end
  end

  describe "missing prices (S4)" do
    setup do
      item = item!(name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-10-01])

      [october, november, december] = Purchasing.outstanding(~D[2026-12-01])
      {:ok, unpriced_old} = Purchasing.settle(october, ~D[2026-10-20])
      {:ok, priced} = Purchasing.settle(november, ~D[2026-11-20], amount_cents: 5_000)
      {:ok, unpriced_new} = Purchasing.settle(december, ~D[2026-12-05])

      %{item: item, priced: priced, unpriced_old: unpriced_old, unpriced_new: unpriced_new}
    end

    test "lists only purchases with no amount, newest period first", ctx do
      ids = Enum.map(Purchasing.missing_prices(), & &1.id)

      assert ids == [ctx.unpriced_new.id, ctx.unpriced_old.id]
      refute ctx.priced.id in ids
    end

    test "preloads the item, so the view can name what was bought", _ctx do
      assert [%{item: %Item{name: "Gas"}} | _] = Purchasing.missing_prices()
    end

    test "counts them for the home screen badge", _ctx do
      assert Purchasing.count_missing_prices() == 2
    end

    test "a zero amount is priced, not missing", ctx do
      {:ok, _} = Purchasing.set_amount(ctx.unpriced_new, 0)

      assert Purchasing.count_missing_prices() == 1
    end
  end

  describe "set_amount/2" do
    setup do
      item!(name: "Omega3")
      [line] = Purchasing.outstanding(~D[2026-12-16])
      {:ok, purchase} = Purchasing.settle(line, ~D[2026-12-16])

      %{purchase: purchase}
    end

    test "fills in a price later (S4)", %{purchase: purchase} do
      assert {:ok, %{amount_cents: 8_700}} = Purchasing.set_amount(purchase, 8_700)
    end

    test "corrects a price that was already entered", %{purchase: purchase} do
      {:ok, purchase} = Purchasing.set_amount(purchase, 8_700)

      assert {:ok, %{amount_cents: 9_100}} = Purchasing.set_amount(purchase, 9_100)
    end

    test "clears a price back to missing", %{purchase: purchase} do
      {:ok, purchase} = Purchasing.set_amount(purchase, 8_700)

      assert {:ok, %{amount_cents: nil}} = Purchasing.set_amount(purchase, nil)
      assert Purchasing.count_missing_prices() == 1
    end

    test "refuses a negative price", %{purchase: purchase} do
      assert {:error, changeset} = Purchasing.set_amount(purchase, -1)
      assert %{amount_cents: ["must be greater than or equal to 0"]} = errors_on(changeset)
    end
  end
end
