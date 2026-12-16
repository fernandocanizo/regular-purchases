defmodule RegularPurchasesUi.MissingPricesScreenTest do
  use Mob.ScreenCase, async: false

  alias RegularPurchases.Purchasing
  alias RegularPurchases.Purchasing.Purchase
  alias RegularPurchases.Repo
  alias RegularPurchasesUi.MissingPricesScreen

  setup tags do
    RegularPurchases.DataCase.setup_sandbox(tags)
  end

  defp item!(name) do
    {:ok, item} =
      Purchasing.create_item(%{
        name: name,
        schedule_kind: :consumable,
        anchor_period: ~D[2026-01-01]
      })

    item
  end

  defp settle!(item, period, opts \\ []) do
    {:ok, purchase} = Purchasing.settle(%{item: item, period: period}, Date.add(period, 5), opts)
    purchase
  end

  describe "mount" do
    test "renders a tree the native layer can draw" do
      settle!(item!("Omega3"), ~D[2026-12-01])

      assert_renderable(mount_screen(MissingPricesScreen))
    end

    test "congratulates rather than showing an empty list" do
      settle!(item!("Omega3"), ~D[2026-12-01], amount_cents: 1000)

      assert text(mount_screen(MissingPricesScreen)) =~ "Every purchase has a price"
    end

    test "lists only the purchases with no amount" do
      item = item!("Omega3")
      unpriced = settle!(item, ~D[2026-12-01])
      settle!(item, ~D[2026-11-01], amount_cents: 1000)

      view = mount_screen(MissingPricesScreen)

      assert Enum.map(assigns(view).purchases, & &1.id) == [unpriced.id]
    end

    test "names what was bought and which period it settled" do
      settle!(item!("Gas"), ~D[2026-11-01])

      body = text(mount_screen(MissingPricesScreen))

      assert body =~ "Gas"
      assert body =~ "November 2026"
    end

    test "counts what is left to do" do
      item = item!("Omega3")
      settle!(item, ~D[2026-12-01])
      settle!(item, ~D[2026-11-01])

      assert text(mount_screen(MissingPricesScreen)) =~ "2 purchases"
    end
  end

  describe "filling a price in (S4)" do
    test "submitting stores it and drops the row off this screen" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      view =
        MissingPricesScreen
        |> mount_screen()
        |> render_info({:change, {:price, purchase.id}, "12,50"})
        |> render_info({:submit, {:price, purchase.id}})

      assert Repo.get!(Purchase, purchase.id).amount_cents == 1250
      assert assigns(view).purchases == []
    end

    test "an empty submission leaves the row alone, since that is the state already" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      view =
        MissingPricesScreen
        |> mount_screen()
        |> render_info({:submit, {:price, purchase.id}})

      assert Repo.get!(Purchase, purchase.id).amount_cents == nil
      assert Enum.map(assigns(view).purchases, & &1.id) == [purchase.id]
    end

    test "an unreadable price changes nothing and says which row is wrong" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      view =
        MissingPricesScreen
        |> mount_screen()
        |> render_info({:change, {:price, purchase.id}, "1,2345"})
        |> render_info({:submit, {:price, purchase.id}})

      assert Repo.get!(Purchase, purchase.id).amount_cents == nil
      assert MapSet.member?(assigns(view).errors, purchase.id)
      assert text(view) =~ "Check the price"
    end

    test "zero is a price, and a real one: some things are free" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      view =
        MissingPricesScreen
        |> mount_screen()
        |> render_info({:change, {:price, purchase.id}, "0"})
        |> render_info({:submit, {:price, purchase.id}})

      assert Repo.get!(Purchase, purchase.id).amount_cents == 0
      assert assigns(view).purchases == []
    end

    test "a change is reported to the screen below" do
      purchase = settle!(item!("Omega3"), ~D[2026-12-01])

      MissingPricesScreen
      |> mount_screen(%{notify: self()})
      |> render_info({:change, {:price, purchase.id}, "12,50"})
      |> render_info({:submit, {:price, purchase.id}})

      assert_received :purchasing_changed
    end
  end

  describe "going back" do
    test "has a way out" do
      labels =
        MissingPricesScreen
        |> mount_screen()
        |> find_all(:button)
        |> Enum.map(& &1.props[:text])

      assert "Back" in labels
    end
  end
end
