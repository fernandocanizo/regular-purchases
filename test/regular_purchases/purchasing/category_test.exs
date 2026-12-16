defmodule RegularPurchases.Purchasing.CategoryTest do
  use RegularPurchases.DataCase, async: false

  alias RegularPurchases.Purchasing.Category

  test "a category needs a name" do
    assert %{name: ["can't be blank"]} = errors_on(Category.changeset(%Category{}, %{}))
  end

  test "position defaults to 0, so a category can be added without ordering it" do
    assert {:ok, category} = Repo.insert(Category.changeset(%Category{}, %{name: "Farmacy"}))
    assert category.position == 0
  end

  test "position is kept when given, since S6 lists categories as filter chips" do
    changeset = Category.changeset(%Category{}, %{name: "Dry fruits", position: 3})

    assert {:ok, %{position: 3}} = Repo.insert(changeset)
  end
end
