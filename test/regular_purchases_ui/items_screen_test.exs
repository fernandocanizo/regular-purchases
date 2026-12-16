defmodule RegularPurchasesUi.ItemsScreenTest do
  use Mob.ScreenCase, async: false

  alias RegularPurchases.Purchasing
  alias RegularPurchasesUi.ItemFormScreen
  alias RegularPurchasesUi.ItemsScreen

  setup tags do
    RegularPurchases.DataCase.setup_sandbox(tags)
  end

  defp item!(attrs) do
    {:ok, item} =
      Purchasing.create_item(
        Map.merge(
          %{name: "Omega3", schedule_kind: :consumable, anchor_period: ~D[2026-12-01]},
          Map.new(attrs)
        )
      )

    item
  end

  defp category!(name) do
    {:ok, category} = Purchasing.create_category(%{name: name})
    category
  end

  # The row's Column carries the item's id, which keeps this away from the
  # chips, the nav buttons and the other rows.
  defp row_buttons(view, item) do
    view
    |> find(:column, id: "item-" <> to_string(item.id))
    |> find_all(:button)
    |> Enum.map(& &1.props[:text])
  end

  defp names(view) do
    view |> assigns() |> Map.get(:active) |> Enum.map(& &1.name)
  end

  describe "the place filter, shared with the Pending screen (S6)" do
    setup do
      farmacy = category!("Farmacy")
      item!(%{name: "Omega3", category_id: farmacy.id})
      item!(%{name: "Walnuts"})

      %{farmacy: farmacy}
    end

    test "offers the same chips the main view does" do
      labels =
        ItemsScreen
        |> mount_screen()
        |> find(:wrap)
        |> find_all(:button)
        |> Enum.map(& &1.props[:text])

      assert labels == ["All", "Farmacy", "Sin clasificar"]
    end

    test "picking a place narrows the list", %{farmacy: farmacy} do
      view = render_info(mount_screen(ItemsScreen), {:tap, {:filter, farmacy.id}})

      assert names(view) == ["Omega3"]
    end

    test "the unclassified chip shows the things with no place at all" do
      view = render_info(mount_screen(ItemsScreen), {:tap, {:filter, :none}})

      assert names(view) == ["Walnuts"]
    end

    test "it opens already filtered by whatever the screen below was showing", %{
      farmacy: farmacy
    } do
      view = mount_screen(ItemsScreen, %{category_id: farmacy.id})

      assert names(view) == ["Omega3"]
    end

    test "changing it here tells the screen below, so the two never disagree", %{
      farmacy: farmacy
    } do
      ItemsScreen
      |> mount_screen(%{notify: self()})
      |> render_info({:tap, {:filter, farmacy.id}})

      assert_received {:filter_changed, reported}
      assert reported == farmacy.id
    end

    test "a retired item is filtered by place as well", %{farmacy: farmacy} do
      retired = item!(%{name: "Vitamin C", category_id: farmacy.id})
      {:ok, _} = Purchasing.retire_item(retired)

      view = render_info(mount_screen(ItemsScreen), {:tap, {:filter, farmacy.id}})

      assert names(view) == ["Omega3"]
      assert Enum.map(assigns(view).retired, & &1.name) == ["Vitamin C"]
    end

    # The Places screen can delete a place while this one is filtered by it.
    test "a filter whose place is gone falls back to showing everything", %{farmacy: farmacy} do
      view = render_info(mount_screen(ItemsScreen), {:tap, {:filter, farmacy.id}})
      assert names(view) == ["Omega3"]

      {:ok, _} = Purchasing.delete_category(farmacy)
      view = render_info(view, :purchasing_changed)

      assert assigns(view).category_id == nil
      assert names(view) == ["Omega3", "Walnuts"]
    end
  end

  describe "mount" do
    test "renders a tree the native layer can draw" do
      item!(%{})

      assert_renderable(mount_screen(ItemsScreen))
    end

    test "says so when there is nothing yet" do
      assert text(mount_screen(ItemsScreen)) =~ "Nothing here yet"
    end

    test "shows what each item is, so the list is readable without opening it" do
      item!(%{name: "Gas", schedule_kind: :fixed, period_months: 2})

      body = text(mount_screen(ItemsScreen))

      assert body =~ "Gas"
      assert body =~ "Fixed schedule"
      assert body =~ "every 2 months"
    end

    test "says 'every month' rather than 'every 1 months'" do
      item!(%{name: "Omega3", period_months: 1})

      assert text(mount_screen(ItemsScreen)) =~ "every month"
    end

    test "separates retired items from live ones" do
      live = item!(%{name: "Omega3"})
      retired = item!(%{name: "Walnuts"})
      {:ok, _} = Purchasing.retire_item(retired)

      view = mount_screen(ItemsScreen)

      assert Enum.map(assigns(view).active, & &1.id) == [live.id]
      assert Enum.map(assigns(view).retired, & &1.id) == [retired.id]
      assert text(view) =~ "Retired"
    end
  end

  describe "navigation" do
    test "Add opens an empty form" do
      view = render_info(mount_screen(ItemsScreen), {:tap, :add})

      assert navigated_to(view) == ItemFormScreen
    end

    test "tapping an item opens its form" do
      item = item!(%{})

      view = render_info(mount_screen(ItemsScreen), {:tap, {:open, item.id}})

      assert navigated_to(view) == ItemFormScreen
    end

    test "has a way back" do
      labels = ItemsScreen |> mount_screen() |> find_all(:button) |> Enum.map(& &1.props[:text])

      assert "Back" in labels
    end
  end

  describe "which buttons a row offers" do
    test "an active item offers both retiring and deleting" do
      item = item!(%{})

      assert row_buttons(mount_screen(ItemsScreen), item) == ["Retire", "Delete"]
    end

    # Retiring is itself the soft delete. On something already retired, Delete
    # is a button that can only fail once anything has been bought against it,
    # which is the usual reason a thing was retired in the first place.
    test "a retired item offers only restoring" do
      item = item!(%{})
      {:ok, _} = Purchasing.retire_item(item)

      assert row_buttons(mount_screen(ItemsScreen), item) == ["Restore"]
    end

    test "retiring an item takes its Delete button away" do
      item = item!(%{})
      view = mount_screen(ItemsScreen)
      assert "Delete" in row_buttons(view, item)

      view = render_info(view, {:tap, {:retire, item.id}})

      refute "Delete" in row_buttons(view, item)
    end

    # The way out for a retired typo, so nothing is actually unreachable.
    test "restoring it brings the Delete button back" do
      item = item!(%{})
      {:ok, _} = Purchasing.retire_item(item)

      view = render_info(mount_screen(ItemsScreen), {:tap, {:restore, item.id}})

      assert row_buttons(view, item) == ["Retire", "Delete"]
    end
  end

  describe "retiring and restoring (S3)" do
    test "retiring keeps the item and its history" do
      item = item!(%{})

      view = render_info(mount_screen(ItemsScreen), {:tap, {:retire, item.id}})

      assert Purchasing.get_item!(item.id).active == false
      assert Enum.map(assigns(view).retired, & &1.id) == [item.id]
    end

    test "restoring brings it back" do
      item = item!(%{})
      {:ok, _} = Purchasing.retire_item(item)

      view = render_info(mount_screen(ItemsScreen), {:tap, {:restore, item.id}})

      assert Purchasing.get_item!(item.id).active == true
      assert Enum.map(assigns(view).active, & &1.id) == [item.id]
    end

    test "a change is reported to the screen below" do
      item = item!(%{})

      ItemsScreen
      |> mount_screen(%{notify: self()})
      |> render_info({:tap, {:retire, item.id}})

      assert_received :purchasing_changed
    end
  end

  describe "passing a change further down" do
    # The form reports to this screen, and this screen has to pass that on:
    # Pending is two levels below and nothing re-mounts on the way back.
    test "a change reported from the form is handed on to the screen below" do
      ItemsScreen
      |> mount_screen(%{notify: self()})
      |> render_info(:purchasing_changed)

      assert_received :purchasing_changed
    end

    test "the list is reloaded too, not just forwarded" do
      view = mount_screen(ItemsScreen, %{notify: self()})

      assert assigns(view).active == []

      item = item!(%{})
      view = render_info(view, :purchasing_changed)

      assert Enum.map(assigns(view).active, & &1.id) == [item.id]
    end
  end

  describe "deleting" do
    test "asks first" do
      item = item!(%{name: "Omega3"})

      view = render_info(mount_screen(ItemsScreen), {:tap, {:delete, item.id}})

      assert [%{title: title}] = alerts(view)
      assert title =~ "Omega3"
      assert Purchasing.get_item(item.id)
    end

    test "deleting an item never bought removes it" do
      item = item!(%{})

      view =
        ItemsScreen
        |> mount_screen()
        |> render_info({:tap, {:delete, item.id}})
        |> answer_alert("Delete")

      assert Purchasing.get_item(item.id) == nil
      assert assigns(view).active == []
    end

    test "refuses once something has been bought, and explains why" do
      item = item!(%{})
      {:ok, _} = Purchasing.settle(%{item: item, period: ~D[2026-12-01]}, ~D[2026-12-10])

      view =
        ItemsScreen
        |> mount_screen()
        |> render_info({:tap, {:delete, item.id}})
        |> answer_alert("Delete")

      assert Purchasing.get_item(item.id)
      assert text(view) =~ "has purchases"
      assert text(view) =~ "Retire"
    end
  end
end
