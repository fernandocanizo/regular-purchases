defmodule RegularPurchases.PurchasingItemsTest do
  use RegularPurchases.DataCase, async: false

  alias RegularPurchases.Purchasing
  alias RegularPurchases.Purchasing.Item

  defp valid_attrs(extra \\ %{}) do
    Map.merge(
      %{name: "Omega3", schedule_kind: :consumable, anchor_period: ~D[2026-12-01]},
      Map.new(extra)
    )
  end

  defp category!(name \\ "Farmacy") do
    {:ok, category} = Purchasing.create_category(%{name: name})
    category
  end

  describe "create_item/1" do
    test "creates one with the defaults S1 asks for" do
      assert {:ok, item} = Purchasing.create_item(valid_attrs())
      assert item.period_months == 1
      assert item.active == true
    end

    test "accepts a longer period and a category" do
      category = category!()

      assert {:ok, %{period_months: 3, category_id: id}} =
               Purchasing.create_item(valid_attrs(%{period_months: 3, category_id: category.id}))

      assert id == category.id
    end

    test "returns the changeset when required fields are missing" do
      assert {:error, changeset} = Purchasing.create_item(%{})
      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end
  end

  describe "list_items/1" do
    setup do
      farmacy = category!("Farmacy")

      {:ok, omega} =
        Purchasing.create_item(valid_attrs(%{name: "Omega3", category_id: farmacy.id}))

      {:ok, walnuts} = Purchasing.create_item(valid_attrs(%{name: "Walnuts"}))
      {:ok, gas} = Purchasing.create_item(valid_attrs(%{name: "Gas", schedule_kind: :fixed}))
      {:ok, retired} = Purchasing.create_item(valid_attrs(%{name: "Aspirin"}))
      {:ok, retired} = Purchasing.retire_item(retired)

      %{farmacy: farmacy, omega: omega, walnuts: walnuts, gas: gas, retired: retired}
    end

    test "returns active items by name" do
      assert Enum.map(Purchasing.list_items(), & &1.name) == ["Gas", "Omega3", "Walnuts"]
    end

    test "includes retired items when asked" do
      assert Enum.map(Purchasing.list_items(include_inactive: true), & &1.name) ==
               ["Aspirin", "Gas", "Omega3", "Walnuts"]
    end

    test "narrows to one category", %{farmacy: farmacy} do
      assert Enum.map(Purchasing.list_items(category_id: farmacy.id), & &1.name) == ["Omega3"]
    end

    test "narrows to the items with no category, which `nil` cannot ask for" do
      assert Enum.map(Purchasing.list_items(category_id: :none), & &1.name) == ["Gas", "Walnuts"]
    end

    test "unclassified still honours the retired split" do
      assert Enum.map(
               Purchasing.list_items(category_id: :none, include_inactive: true),
               & &1.name
             ) ==
               ["Aspirin", "Gas", "Walnuts"]
    end

    # `nil` means "do not filter" and `:none` means "filter to the unplaced".
    test "`nil` and `:none` are different questions" do
      everything = Enum.map(Purchasing.list_items(category_id: nil), & &1.name)
      unplaced = Enum.map(Purchasing.list_items(category_id: :none), & &1.name)

      assert everything == ["Gas", "Omega3", "Walnuts"]
      assert unplaced == ["Gas", "Walnuts"]
    end

    test "preloads the category so the list can show it" do
      assert [%{category: nil} | _] =
               Purchasing.list_items(category_id: nil) |> Enum.sort_by(& &1.name)
    end
  end

  describe "get_item/1 and get_item!/1" do
    test "find an item" do
      {:ok, item} = Purchasing.create_item(valid_attrs())

      assert Purchasing.get_item(item.id).name == "Omega3"
      assert Purchasing.get_item!(item.id).name == "Omega3"
    end

    test "disagree about what missing means" do
      assert Purchasing.get_item(123_456) == nil
      assert_raise Ecto.NoResultsError, fn -> Purchasing.get_item!(123_456) end
    end
  end

  describe "update_item/2" do
    test "changes the period and the kind" do
      {:ok, item} = Purchasing.create_item(valid_attrs())

      assert {:ok, %{period_months: 2, schedule_kind: :fixed}} =
               Purchasing.update_item(item, %{period_months: 2, schedule_kind: :fixed})
    end

    test "refuses a period below one month" do
      {:ok, item} = Purchasing.create_item(valid_attrs())

      assert {:error, changeset} = Purchasing.update_item(item, %{period_months: 0})
      assert %{period_months: ["must be greater than or equal to 1"]} = errors_on(changeset)
    end
  end

  describe "retire_item/1 and restore_item/1" do
    test "retiring hides the item but keeps its purchases (S3)" do
      {:ok, item} = Purchasing.create_item(valid_attrs(%{anchor_period: ~D[2026-11-01]}))
      [line] = Purchasing.outstanding(~D[2026-12-01])
      {:ok, purchase} = Purchasing.settle(line, ~D[2026-12-01])

      assert {:ok, %{active: false}} = Purchasing.retire_item(item)
      assert Purchasing.list_items() == []
      assert Purchasing.outstanding(~D[2026-12-01]) == []
      assert Repo.get(RegularPurchases.Purchasing.Purchase, purchase.id)
    end

    test "restoring brings it back" do
      {:ok, item} = Purchasing.create_item(valid_attrs())
      {:ok, item} = Purchasing.retire_item(item)

      assert {:ok, %{active: true}} = Purchasing.restore_item(item)
      assert Enum.map(Purchasing.list_items(), & &1.name) == ["Omega3"]
    end
  end

  describe "delete_item/1" do
    test "deletes an item that was never bought, for fixing a typo" do
      {:ok, item} = Purchasing.create_item(valid_attrs(%{name: "Omga3"}))

      assert {:ok, _} = Purchasing.delete_item(item)
      assert Purchasing.get_item(item.id) == nil
    end

    test "refuses one with history, because deleting it would destroy the record" do
      {:ok, item} = Purchasing.create_item(valid_attrs(%{anchor_period: ~D[2026-11-01]}))
      [line] = Purchasing.outstanding(~D[2026-12-01])
      {:ok, _} = Purchasing.settle(line, ~D[2026-12-01])

      assert {:error, :has_purchases} = Purchasing.delete_item(item)
      assert %Item{} = Purchasing.get_item(item.id)
    end
  end

  test "change_item/2 returns a changeset for a form" do
    assert %Ecto.Changeset{} = Purchasing.change_item(%Item{})
  end
end
