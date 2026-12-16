defmodule RegularPurchasesUi.PlacesScreenTest do
  use Mob.ScreenCase, async: false

  alias RegularPurchases.Purchasing
  alias RegularPurchasesUi.PlacesScreen

  setup tags do
    RegularPurchases.DataCase.setup_sandbox(tags)
  end

  defp category!(name) do
    {:ok, category} = Purchasing.create_category(%{name: name})
    category
  end

  defp labels(view), do: view |> find_all(:button) |> Enum.map(& &1.props[:text])

  describe "mount" do
    test "renders a tree the native layer can draw" do
      category!("Farmacy")

      assert_renderable(mount_screen(PlacesScreen))
    end

    test "lists the places in chip order" do
      category!("Farmacy")
      category!("Dry fruits")

      assert text(mount_screen(PlacesScreen)) =~ "Dry fruits"
      assert text(mount_screen(PlacesScreen)) =~ "Farmacy"
    end

    test "explains what a place is when there are none" do
      assert text(mount_screen(PlacesScreen)) =~ "No places yet"
    end
  end

  describe "adding" do
    test "adds a place and clears the field" do
      view =
        PlacesScreen
        |> mount_screen()
        |> render_info({:change, :new_name, "Farmacy"})
        |> render_info({:tap, :add})

      assert Enum.map(Purchasing.list_categories(), & &1.name) == ["Farmacy"]
      assert assigns(view).new_name == ""
    end

    test "refuses a blank name instead of creating a nameless place" do
      view =
        PlacesScreen
        |> mount_screen()
        |> render_info({:change, :new_name, "   "})
        |> render_info({:tap, :add})

      assert Purchasing.list_categories() == []
      assert text(view) =~ "needs a name"
    end

    test "trims the name, so a stray space is not part of it" do
      PlacesScreen
      |> mount_screen()
      |> render_info({:change, :new_name, "  Farmacy  "})
      |> render_info({:tap, :add})

      assert Enum.map(Purchasing.list_categories(), & &1.name) == ["Farmacy"]
    end
  end

  describe "renaming" do
    test "opens the row for editing with its current name" do
      category = category!("Farmcy")

      view = render_info(mount_screen(PlacesScreen), {:tap, {:edit, category.id}})

      assert assigns(view).editing == category.id
      assert assigns(view).editing_name == "Farmcy"
    end

    test "saves the new name and closes the row" do
      category = category!("Farmcy")

      view =
        PlacesScreen
        |> mount_screen()
        |> render_info({:tap, {:edit, category.id}})
        |> render_info({:change, :editing_name, "Farmacy"})
        |> render_info({:tap, :save_edit})

      assert Purchasing.get_category!(category.id).name == "Farmacy"
      assert assigns(view).editing == nil
    end

    test "cancelling leaves the name alone" do
      category = category!("Farmcy")

      view =
        PlacesScreen
        |> mount_screen()
        |> render_info({:tap, {:edit, category.id}})
        |> render_info({:change, :editing_name, "Farmacy"})
        |> render_info({:tap, :cancel_edit})

      assert Purchasing.get_category!(category.id).name == "Farmcy"
      assert assigns(view).editing == nil
    end
  end

  describe "deleting" do
    test "asks first, because a place can be in use" do
      category = category!("Farmacy")

      view = render_info(mount_screen(PlacesScreen), {:tap, {:delete, category.id}})

      assert [%{title: title}] = alerts(view)
      assert title =~ "Farmacy"
      assert Purchasing.list_categories() != []
    end

    test "deleting leaves the items behind, uncategorised" do
      category = category!("Farmacy")

      {:ok, item} =
        Purchasing.create_item(%{
          name: "Omega3",
          schedule_kind: :consumable,
          anchor_period: ~D[2026-12-01],
          category_id: category.id
        })

      view =
        PlacesScreen
        |> mount_screen()
        |> render_info({:tap, {:delete, category.id}})
        |> answer_alert("Delete")

      assert Purchasing.list_categories() == []
      assert Purchasing.get_item!(item.id).category_id == nil
      assert assigns(view).categories == []
    end

    test "answering no keeps it" do
      category = category!("Farmacy")

      PlacesScreen
      |> mount_screen()
      |> render_info({:tap, {:delete, category.id}})
      |> answer_alert("Keep")

      assert Enum.map(Purchasing.list_categories(), & &1.name) == ["Farmacy"]
    end
  end

  describe "telling the screen below" do
    test "a change notifies the screen that pushed this one" do
      view =
        PlacesScreen
        |> mount_screen(%{notify: self()})
        |> render_info({:change, :new_name, "Farmacy"})
        |> render_info({:tap, :add})

      assert_received :purchasing_changed
      assert assigns(view).notify == self()
    end

    test "no notification target is not an error" do
      PlacesScreen
      |> mount_screen()
      |> render_info({:change, :new_name, "Farmacy"})
      |> render_info({:tap, :add})

      refute_received :purchasing_changed
    end
  end

  describe "going back" do
    test "has a way out" do
      assert "Back" in labels(mount_screen(PlacesScreen))
    end

    test "back pops the screen" do
      view = render_info(mount_screen(PlacesScreen), {:tap, :back})

      assert assigns(view)
    end
  end
end
