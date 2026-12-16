defmodule RegularPurchases.Purchasing.ItemTest do
  use RegularPurchases.DataCase, async: false

  alias RegularPurchases.Purchasing.Category
  alias RegularPurchases.Purchasing.Item

  defp category!(name \\ "Farmacy") do
    Repo.insert!(Category.changeset(%Category{}, %{name: name}))
  end

  defp valid_attrs(extra \\ %{}) do
    Map.merge(%{name: "Omega3", schedule_kind: :consumable, anchor_period: ~D[2026-12-01]}, extra)
  end

  test "an item needs a name, a kind and an anchor period" do
    errors = errors_on(Item.changeset(%Item{}, %{}))

    assert %{name: ["can't be blank"], schedule_kind: ["can't be blank"]} = errors
    assert %{anchor_period: ["can't be blank"]} = errors
  end

  test "period_months defaults to 1 and is not required at input time (S1)" do
    assert {:ok, item} = Repo.insert(Item.changeset(%Item{}, valid_attrs()))
    assert item.period_months == 1
  end

  test "period_months accepts a longer period from the dropdown (S1)" do
    assert {:ok, %{period_months: 3}} =
             Repo.insert(Item.changeset(%Item{}, valid_attrs(%{period_months: 3})))
  end

  test "period_months below one is rejected, since the schedule cannot advance" do
    assert %{period_months: ["must be greater than or equal to 1"]} =
             errors_on(Item.changeset(%Item{}, valid_attrs(%{period_months: 0})))
  end

  test "schedule_kind is one of the two kinds in S3" do
    assert %{schedule_kind: ["is invalid"]} =
             errors_on(Item.changeset(%Item{}, valid_attrs(%{schedule_kind: :whenever})))

    for kind <- [:consumable, :fixed] do
      assert {:ok, %{schedule_kind: ^kind}} =
               Repo.insert(Item.changeset(%Item{}, valid_attrs(%{schedule_kind: kind})))
    end
  end

  test "anchor_period is normalised to the first of its month (S2)" do
    changeset = Item.changeset(%Item{}, valid_attrs(%{anchor_period: ~D[2026-12-23]}))

    assert {:ok, %{anchor_period: ~D[2026-12-01]}} = Repo.insert(changeset)
  end

  test "active defaults to true, and retiring an item does not delete it (S3)" do
    assert {:ok, item} = Repo.insert(Item.changeset(%Item{}, valid_attrs()))
    assert item.active == true

    assert {:ok, %{active: false}} = Repo.update(Item.changeset(item, %{active: false}))
  end

  test "a category is optional, so an item can exist before categories do (S6)" do
    assert {:ok, %{category_id: nil}} = Repo.insert(Item.changeset(%Item{}, valid_attrs()))

    category = category!()

    assert {:ok, %{category_id: id}} =
             Repo.insert(Item.changeset(%Item{}, valid_attrs(%{category_id: category.id})))

    assert id == category.id
  end

  test "a category that does not exist is rejected by the database" do
    changeset = Item.changeset(%Item{}, valid_attrs(%{category_id: 123_456}))

    # Enforced, but raised rather than returned: SQLite names no constraint.
    assert_raise Ecto.ConstraintError, fn -> Repo.insert(changeset) end
  end
end
