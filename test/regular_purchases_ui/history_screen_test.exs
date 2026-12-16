defmodule RegularPurchasesUi.HistoryScreenTest do
  use Mob.ScreenCase, async: false

  alias RegularPurchases.Purchasing
  alias RegularPurchases.Purchasing.Purchase
  alias RegularPurchases.Repo
  alias RegularPurchasesUi.HistoryScreen

  setup tags do
    RegularPurchases.DataCase.setup_sandbox(tags)
  end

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

  describe "mount" do
    test "renders a tree the native layer can draw" do
      settle!(item!("Omega3"), ~D[2026-12-01], amount_cents: 1250)

      assert_renderable(mount_screen(HistoryScreen))
    end

    test "says so when nothing has been bought" do
      assert text(mount_screen(HistoryScreen)) =~ "Nothing bought yet"
    end
  end

  describe "grouping (S5)" do
    test "groups by the period covered, not the day it was paid" do
      item = item!("Gas", %{schedule_kind: :fixed})
      # November's bill, paid in December.
      {:ok, _} = Purchasing.settle(%{item: item, period: ~D[2026-11-01]}, ~D[2026-12-05])

      view = mount_screen(HistoryScreen)

      assert Enum.map(assigns(view).groups, &elem(&1, 0)) == [~D[2026-11-01]]
      assert text(view) =~ "November 2026"
    end

    test "newest period first" do
      item = item!("Omega3")
      settle!(item, ~D[2026-10-01])
      settle!(item, ~D[2026-12-01])

      groups = Enum.map(assigns(mount_screen(HistoryScreen)).groups, &elem(&1, 0))

      assert groups == [~D[2026-12-01], ~D[2026-10-01]]
    end

    test "shows what each period cost, counting only the priced ones" do
      item = item!("Omega3")
      settle!(item, ~D[2026-12-01], amount_cents: 123_456)
      settle!(item, ~D[2026-12-01])

      assert text(mount_screen(HistoryScreen)) =~ "1.234,56"
    end

    test "names the day the purchase actually happened" do
      settle!(item!("Omega3"), ~D[2026-12-01], amount_cents: 500)

      assert text(mount_screen(HistoryScreen)) =~ "6 December"
    end
  end

  describe "render/1 is pure" do
    # `usage-rules.md`: "Keep render/1 pure." The period totals used to be
    # computed inside the heading, so every keystroke in a price field fired one
    # query per period on screen.
    test "the totals are in assigns, not computed while rendering" do
      item = item!("Omega3")
      settle!(item, ~D[2026-12-01], amount_cents: 1250)
      settle!(item, ~D[2026-11-01], amount_cents: 300)

      assert assigns(mount_screen(HistoryScreen)).totals == %{
               ~D[2026-12-01] => 1250,
               ~D[2026-11-01] => 300
             }
    end
  end

  describe "editing a price (S4)" do
    test "the field starts at the stored amount" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01], amount_cents: 1250)

      view = mount_screen(HistoryScreen)

      assert assigns(view).drafts[purchase.id] == "12,50"
    end

    test "an unpriced purchase starts empty" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      assert assigns(mount_screen(HistoryScreen)).drafts[purchase.id] == ""
    end

    test "submitting stores it as cents" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      HistoryScreen
      |> mount_screen()
      |> render_info({:change, {:price, purchase.id}, "1.234,56"})
      |> render_info({:submit, {:price, purchase.id}})

      assert Repo.get!(Purchase, purchase.id).amount_cents == 123_456
    end

    test "clearing it puts the purchase back among the missing prices" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01], amount_cents: 1250)

      HistoryScreen
      |> mount_screen()
      |> render_info({:change, {:price, purchase.id}, ""})
      |> render_info({:submit, {:price, purchase.id}})

      assert Repo.get!(Purchase, purchase.id).amount_cents == nil
    end

    test "an unreadable price changes nothing and says which row is wrong" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01], amount_cents: 1250)

      view =
        HistoryScreen
        |> mount_screen()
        |> render_info({:change, {:price, purchase.id}, "1,2345"})
        |> render_info({:submit, {:price, purchase.id}})

      assert Repo.get!(Purchase, purchase.id).amount_cents == 1250
      assert MapSet.member?(assigns(view).errors, purchase.id)
      assert text(view) =~ "Check the price"
    end

    test "a stored price updates the period total" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      view =
        HistoryScreen
        |> mount_screen()
        |> render_info({:change, {:price, purchase.id}, "20"})
        |> render_info({:submit, {:price, purchase.id}})

      assert text(view) =~ "20,00"
    end

    test "a change is reported to the screen below" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      HistoryScreen
      |> mount_screen(%{notify: self()})
      |> render_info({:change, {:price, purchase.id}, "20"})
      |> render_info({:submit, {:price, purchase.id}})

      assert_received :purchasing_changed
    end
  end

  describe "deleting a purchase" do
    test "asks first" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      view = render_info(mount_screen(HistoryScreen), {:tap, {:delete, purchase.id}})

      assert [%{title: title}] = alerts(view)
      assert title =~ "Omega3"
      assert Repo.all(Purchase) != []
    end

    test "confirming removes it, so the period is owed again" do
      item = item!("Omega3", %{anchor_period: ~D[2026-12-01]})
      purchase = settle!(item, ~D[2026-12-01])

      view =
        HistoryScreen
        |> mount_screen()
        |> render_info({:tap, {:delete, purchase.id}})
        |> answer_alert("Delete")

      assert Repo.all(Purchase) == []
      assert assigns(view).groups == []
    end

    test "answering no keeps it" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      HistoryScreen
      |> mount_screen()
      |> render_info({:tap, {:delete, purchase.id}})
      |> answer_alert("Keep")

      assert Repo.get(Purchase, purchase.id)
    end
  end

  describe "paging" do
    test "loads a page at a time" do
      item = item!("Omega3")
      for m <- 1..8, do: settle!(item, Date.new!(2026, m, 1))

      view = mount_screen(HistoryScreen, %{page_size: 3})

      # Newest period first, so the first page is August, July, June.
      assert Enum.map(assigns(view).purchases, & &1.period) == [
               ~D[2026-08-01],
               ~D[2026-07-01],
               ~D[2026-06-01]
             ]
    end

    test "reaching the end loads the next page" do
      item = item!("Omega3")
      for m <- 1..8, do: settle!(item, Date.new!(2026, m, 1))

      view =
        HistoryScreen
        |> mount_screen(%{page_size: 3})
        |> render_info({:tap, :load_more})

      assert Enum.map(assigns(view).purchases, & &1.period) == [
               ~D[2026-08-01],
               ~D[2026-07-01],
               ~D[2026-06-01],
               ~D[2026-05-01],
               ~D[2026-04-01],
               ~D[2026-03-01]
             ]
    end

    test "is idempotent at the end, because Android re-fires on every scroll back" do
      item = item!("Omega3")
      for m <- 1..2, do: settle!(item, Date.new!(2026, m, 1))

      view =
        HistoryScreen
        |> mount_screen(%{page_size: 3})
        |> render_info({:tap, :load_more})
        |> render_info({:tap, :load_more})

      assert Enum.map(assigns(view).purchases, & &1.period) == [
               ~D[2026-02-01],
               ~D[2026-01-01]
             ]
    end
  end
end
