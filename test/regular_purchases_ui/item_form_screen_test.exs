defmodule RegularPurchasesUi.ItemFormScreenTest do
  use Mob.ScreenCase, async: false

  alias RegularPurchases.Purchasing
  alias RegularPurchasesUi.ItemFormScreen

  setup tags do
    RegularPurchases.DataCase.setup_sandbox(tags)
  end

  @today ~D[2026-12-16]

  defp mount_form(params \\ %{}) do
    mount_screen(ItemFormScreen, Map.put(params, :today, @today))
  end

  defp category!(name) do
    {:ok, category} = Purchasing.create_category(%{name: name})
    category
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

  describe "a new item (S1)" do
    test "renders a tree the native layer can draw" do
      assert_renderable(mount_form())
    end

    test "defaults to a monthly consumable in the current month, needing no input" do
      assigns = assigns(mount_form())

      assert assigns.name == ""
      assert assigns.period_months == 1
      assert assigns.schedule_kind == :consumable
      assert assigns.active == true
      assert assigns.anchor_period == ~D[2026-12-01]
      assert assigns.category_id == nil
    end

    test "saves with nothing but a name, which is what S1 asks for" do
      view =
        mount_form()
        |> render_info({:change, :name, "Omega3"})
        |> render_info({:tap, :save})

      assert [%{name: "Omega3", period_months: 1, schedule_kind: :consumable}] =
               Purchasing.list_items()

      # `Mob.Socket.pop_screen/1` records `{:pop}` (socket.ex:217), so this is
      # how a screen test says "and it closed itself".
      assert navigated_to(view) == {:pop}
    end

    test "refuses to save a nameless item" do
      view =
        mount_form()
        |> render_info({:change, :name, "  "})
        |> render_info({:tap, :save})

      assert Purchasing.list_items() == []
      assert text(view) =~ "needs a name"
    end

    test "trims the name" do
      mount_form()
      |> render_info({:change, :name, "  Omega3 "})
      |> render_info({:tap, :save})

      assert [%{name: "Omega3"}] = Purchasing.list_items()
    end

    test "tells the screen below that something changed" do
      mount_form(%{notify: self()})
      |> render_info({:change, :name, "Omega3"})
      |> render_info({:tap, :save})

      assert_received :purchasing_changed
    end
  end

  describe "the period menu (S1)" do
    test "offers month counts, since Mob has no dropdown primitive" do
      view = render_info(mount_form(), {:tap, :choose_period})

      assert [%{kind: :action_sheet, buttons: buttons}] = alerts(view)
      assert Enum.any?(buttons, &(&1.label == "Every month"))
      assert Enum.any?(buttons, &(&1.label == "Every 2 months"))
      assert Enum.any?(buttons, &(&1.label == "Every 12 months"))
    end

    test "choosing one sets the period" do
      view =
        mount_form()
        |> render_info({:tap, :choose_period})
        |> answer_alert("Every 3 months")

      assert assigns(view).period_months == 3
      # The chosen period is a Button label, and `text/1` reads `:text` nodes
      # only, so it is read off the tree.
      assert view
             |> find_all(:button)
             |> Enum.map(& &1.props[:text])
             |> Enum.member?("Every 3 months")
    end

    test "the chosen period is what gets saved" do
      mount_form()
      |> render_info({:change, :name, "Gas"})
      |> render_info({:tap, :choose_period})
      |> answer_alert("Every 2 months")
      |> render_info({:tap, :save})

      assert [%{period_months: 2}] = Purchasing.list_items()
    end
  end

  describe "the place picker (S6)" do
    # A sheet rather than an action sheet: the number of places is unbounded,
    # and an action sheet's answer is an atom, so offering one row per place
    # would mean minting an atom per database row. Sheet rows carry an
    # ordinary tag, which can be any term.
    test "the sheet is closed until asked for" do
      refute find(mount_form(), :sheet)
    end

    test "opening it offers every place, plus none" do
      category!("Farmacy")

      view = render_info(mount_form(), {:tap, :choose_place})

      assert find(view, :sheet)

      labels = view |> find(:sheet) |> find_all(:button) |> Enum.map(& &1.props[:text])
      assert "Farmacy" in labels
      assert "No place" in labels
    end

    test "choosing one sets it, closes the sheet, and it is what gets saved" do
      category = category!("Farmacy")

      view =
        mount_form()
        |> render_info({:change, :name, "Omega3"})
        |> render_info({:tap, :choose_place})
        |> render_info({:tap, {:pick_place, category.id}})

      refute find(view, :sheet)

      render_info(view, {:tap, :save})

      assert [%{category_id: id}] = Purchasing.list_items()
      assert id == category.id
    end

    test "clearing the place puts it back to none" do
      category = category!("Farmacy")

      view =
        mount_form()
        |> render_info({:tap, :choose_place})
        |> render_info({:tap, {:pick_place, category.id}})
        |> render_info({:tap, :choose_place})
        |> render_info({:tap, {:pick_place, nil}})

      assert assigns(view).category_id == nil
    end

    test "swiping the sheet away changes nothing" do
      category = category!("Farmacy")

      view =
        mount_form()
        |> render_info({:tap, {:kind, :fixed}})
        |> render_info({:tap, :choose_place})
        |> render_info({:dismiss, :place_sheet})

      refute find(view, :sheet)
      assert assigns(view).category_id == nil
      assert category
    end

    test "says where to add a place when there are none" do
      view = render_info(mount_form(), {:tap, :choose_place})

      labels = view |> find(:sheet) |> find_all(:button) |> Enum.map(& &1.props[:text])
      assert labels == ["No place"]
      assert text(view) =~ "Places"
    end
  end

  describe "the kind (S3)" do
    test "switching to fixed changes the kind and explains it" do
      view = render_info(mount_form(), {:tap, {:kind, :fixed}})

      assert assigns(view).schedule_kind == :fixed
      assert text(view) =~ "keeps billing"
    end

    test "a consumable explains that the clock restarts" do
      assert text(mount_form()) =~ "restarts"
    end

    test "the chosen kind is what gets saved" do
      mount_form()
      |> render_info({:change, :name, "Gas"})
      |> render_info({:tap, {:kind, :fixed}})
      |> render_info({:tap, :save})

      assert [%{schedule_kind: :fixed}] = Purchasing.list_items()
    end
  end

  describe "the anchor month" do
    test "steps back and forward a month at a time, across a year boundary" do
      view =
        mount_form()
        |> render_info({:tap, :anchor_back})
        |> render_info({:tap, :anchor_back})

      assert assigns(view).anchor_period == ~D[2026-10-01]

      view = render_info(view, {:tap, :anchor_forward})

      assert assigns(view).anchor_period == ~D[2026-11-01]
    end

    test "is only shown for a fixed item, where it decides which months it falls on" do
      refute text(mount_form()) =~ "Starts"
      assert text(render_info(mount_form(), {:tap, {:kind, :fixed}})) =~ "Starts"
    end

    test "the chosen anchor is what gets saved" do
      mount_form()
      |> render_info({:change, :name, "Gas"})
      |> render_info({:tap, {:kind, :fixed}})
      |> render_info({:tap, :anchor_back})
      |> render_info({:tap, :save})

      assert [%{anchor_period: ~D[2026-11-01]}] = Purchasing.list_items()
    end
  end

  describe "editing an existing item" do
    test "arrives with every field filled in" do
      category = category!("Farmacy")

      item =
        item!(%{
          name: "Gas",
          schedule_kind: :fixed,
          period_months: 2,
          anchor_period: ~D[2026-03-01],
          category_id: category.id
        })

      assigns = assigns(mount_form(%{item_id: item.id}))

      assert assigns.name == "Gas"
      assert assigns.schedule_kind == :fixed
      assert assigns.period_months == 2
      assert assigns.anchor_period == ~D[2026-03-01]
      assert assigns.category_id == category.id
    end

    test "saving updates rather than creating a second one" do
      item = item!(%{name: "Omega3"})

      mount_form(%{item_id: item.id})
      |> render_info({:change, :name, "Omega 3"})
      |> render_info({:tap, :save})

      assert [%{name: "Omega 3"}] = Purchasing.list_items()
    end

    test "warns that changing a fixed item's period re-derives the whole track" do
      item = item!(%{name: "Gas", schedule_kind: :fixed, period_months: 3})

      assert text(mount_form(%{item_id: item.id})) =~ "from the month it starts"
    end

    test "cancelling writes nothing" do
      item = item!(%{name: "Omega3"})

      mount_form(%{item_id: item.id})
      |> render_info({:change, :name, "Changed"})
      |> render_info({:tap, :cancel})

      assert [%{name: "Omega3"}] = Purchasing.list_items()
    end
  end
end
