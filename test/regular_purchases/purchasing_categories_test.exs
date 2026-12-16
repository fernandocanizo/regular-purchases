defmodule RegularPurchases.PurchasingCategoriesTest do
  use RegularPurchases.DataCase, async: false

  alias RegularPurchases.Purchasing
  alias RegularPurchases.Purchasing.Category
  alias RegularPurchases.Purchasing.Item

  describe "create_category/1" do
    test "creates one from a name alone" do
      assert {:ok, %Category{name: "Farmacy", position: 0}} =
               Purchasing.create_category(%{name: "Farmacy"})
    end

    test "returns the changeset when the name is missing" do
      assert {:error, changeset} = Purchasing.create_category(%{})
      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end
  end

  describe "list_categories/0" do
    test "orders by position, then by name, so the chips are stable (S6)" do
      {:ok, _} = Purchasing.create_category(%{name: "Walnuts", position: 1})
      {:ok, _} = Purchasing.create_category(%{name: "Farmacy", position: 0})
      {:ok, _} = Purchasing.create_category(%{name: "Almonds", position: 1})

      assert Enum.map(Purchasing.list_categories(), & &1.name) == [
               "Farmacy",
               "Almonds",
               "Walnuts"
             ]
    end

    test "is empty before anything is added" do
      assert Purchasing.list_categories() == []
    end
  end

  describe "get_category!/1" do
    test "returns the category" do
      {:ok, category} = Purchasing.create_category(%{name: "Farmacy"})

      assert Purchasing.get_category!(category.id).name == "Farmacy"
    end

    test "raises when it does not exist" do
      assert_raise Ecto.NoResultsError, fn -> Purchasing.get_category!(123_456) end
    end
  end

  describe "update_category/2" do
    test "renames and repositions" do
      {:ok, category} = Purchasing.create_category(%{name: "Farmacy"})

      assert {:ok, %{name: "Pharmacy", position: 2}} =
               Purchasing.update_category(category, %{name: "Pharmacy", position: 2})
    end

    test "refuses to blank the name" do
      {:ok, category} = Purchasing.create_category(%{name: "Farmacy"})

      assert {:error, changeset} = Purchasing.update_category(category, %{name: ""})
      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end
  end

  describe "delete_category/1" do
    test "removes it" do
      {:ok, category} = Purchasing.create_category(%{name: "Farmacy"})

      assert {:ok, _} = Purchasing.delete_category(category)
      assert Purchasing.list_categories() == []
    end

    test "leaves its items alone, uncategorised" do
      {:ok, category} = Purchasing.create_category(%{name: "Farmacy"})

      {:ok, item} =
        Purchasing.create_item(%{
          name: "Omega3",
          schedule_kind: :consumable,
          anchor_period: ~D[2026-12-01],
          category_id: category.id
        })

      assert {:ok, _} = Purchasing.delete_category(category)

      assert %Item{category_id: nil, name: "Omega3"} = Repo.get!(Item, item.id)
    end
  end

  test "change_category/2 returns a changeset for a form" do
    assert %Ecto.Changeset{} = Purchasing.change_category(%Category{})
  end
end
