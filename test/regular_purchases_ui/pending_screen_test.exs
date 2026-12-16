defmodule RegularPurchasesUi.PendingScreenTest do
  @moduledoc """
  Tier-1 screen tests: the screen runs in the BEAM against a sandboxed
  database, no device needed.

  `mount/3` takes `today` as a param so these tests do not depend on the
  calendar. On device nothing passes it and the screen falls back to
  `RegularPurchases.Clock.today/0`.
  """
  use Mob.ScreenCase, async: false

  alias RegularPurchases.Purchasing
  alias RegularPurchases.Purchasing.Purchase
  alias RegularPurchases.Repo
  alias RegularPurchasesUi.PendingScreen

  setup tags do
    RegularPurchases.DataCase.setup_sandbox(tags)
  end

  @today ~D[2026-12-16]

  defp mount_pending(params \\ %{}) do
    mount_screen(PendingScreen, Map.put(params, :today, @today))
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

  defp tag(item, period), do: {:settle, item.id, Date.to_iso8601(period)}

  # `text/1` gathers `:text` nodes only, so a Button's label is not in it. The
  # chips live in the one `:wrap`, which keeps this away from the nav buttons.
  # With no categories there are no chips and no `:wrap` at all, so `find/2`
  # returns nil and `find_all/2` would raise on it.
  defp chip_labels(view) do
    case find(view, :wrap) do
      nil -> []
      wrap -> wrap |> find_all(:button) |> Enum.map(& &1.props[:text])
    end
  end

  # Every button that is not a filter chip: the badge and the nav row.
  defp nav_labels(view) do
    chips = chip_labels(view)

    view |> find_all(:button) |> Enum.map(& &1.props[:text]) |> Enum.reject(&(&1 in chips))
  end

  describe "mount" do
    test "renders a tree the native layer can draw" do
      item!(%{})

      assert_renderable(mount_pending())
    end

    test "says so plainly when there is nothing to buy" do
      assert text(mount_pending()) =~ "Nothing pending"
    end

    test "falls back to the device clock when no date is given" do
      view = mount_screen(PendingScreen)

      assert assigns(view).today == RegularPurchases.Clock.today()
    end
  end

  describe "the outstanding list (S5)" do
    test "shows one line per unpaid period, naming the period" do
      item!(%{name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-10-01]})

      body = text(mount_pending())

      # October, November and December are each their own obligation.
      assert body =~ "Gas"
      assert body =~ "October 2026"
      assert body =~ "November 2026"
      assert body =~ "December 2026"
    end

    test "carries the lines in the order the schedule put them" do
      item!(%{name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-10-01]})

      periods = Enum.map(assigns(mount_pending()).lines, & &1.period)

      assert periods == [~D[2026-10-01], ~D[2026-11-01], ~D[2026-12-01]]
    end
  end

  describe "settling (S4)" do
    test "ticking the toggle records the purchase and drops the line" do
      item = item!(%{name: "Omega3"})
      view = mount_pending()

      assert [%{period: ~D[2026-12-01]}] = assigns(view).lines

      view = render_info(view, {:change, tag(item, ~D[2026-12-01]), true})

      assert assigns(view).lines == []
      assert [%Purchase{amount_cents: nil, period: ~D[2026-12-01]}] = Repo.all(Purchase)
    end

    test "swiping right settles it too (S7)" do
      item = item!(%{name: "Omega3"})

      view = render_info(mount_pending(), {:swipe_right, tag(item, ~D[2026-12-01])})

      assert assigns(view).lines == []
      assert [%Purchase{}] = Repo.all(Purchase)
    end

    test "records the day it happened, not the period it settles" do
      item = item!(%{name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-11-01]})

      render_info(mount_pending(), {:change, tag(item, ~D[2026-11-01]), true})

      assert [%Purchase{period: ~D[2026-11-01], purchased_on: @today}] = Repo.all(Purchase)
    end

    test "a consumable settles into the month it was bought, not the line's period" do
      # Last bought long ago, so the line is an old period; buying it today
      # must land in December, which is S3's re-anchoring.
      item = item!(%{name: "Omega3", anchor_period: ~D[2026-09-01]})

      render_info(mount_pending(), {:change, tag(item, ~D[2026-09-01]), true})

      assert [%Purchase{period: ~D[2026-12-01]}] = Repo.all(Purchase)
    end

    test "untoggling does nothing: a purchase is recorded, not held" do
      item = item!(%{})

      view = render_info(mount_pending(), {:change, tag(item, ~D[2026-12-01]), false})

      assert [%{period: ~D[2026-12-01]}] = assigns(view).lines
      assert Repo.all(Purchase) == []
    end
  end

  describe "the optional price (S4, S8)" do
    test "a typed price is stored as integer cents" do
      item = item!(%{})
      key = tag(item, ~D[2026-12-01])

      mount_pending()
      |> render_info({:change, {:price, item.id, Date.to_iso8601(~D[2026-12-01])}, "1.234,56"})
      |> render_info({:change, key, true})

      assert [%Purchase{amount_cents: 123_456}] = Repo.all(Purchase)
    end

    test "an empty price leaves the purchase among the missing prices" do
      item = item!(%{})

      view =
        mount_pending()
        |> render_info({:change, {:price, item.id, "2026-12-01"}, ""})
        |> render_info({:change, tag(item, ~D[2026-12-01]), true})

      assert [%Purchase{amount_cents: nil}] = Repo.all(Purchase)
      assert assigns(view).missing_count == 1
    end

    test "an unreadable price refuses to settle and says which line is wrong" do
      item = item!(%{})
      key = tag(item, ~D[2026-12-01])

      view =
        mount_pending()
        |> render_info({:change, {:price, item.id, "2026-12-01"}, "12,3456"})
        |> render_info({:change, key, true})

      assert Repo.all(Purchase) == []
      assert [%{period: ~D[2026-12-01]}] = assigns(view).lines
      assert MapSet.member?(assigns(view).price_errors, {item.id, "2026-12-01"})
      assert text(view) =~ "Check the price"
    end

    test "correcting an unreadable price clears the complaint" do
      item = item!(%{})

      view =
        mount_pending()
        |> render_info({:change, {:price, item.id, "2026-12-01"}, "12,3456"})
        |> render_info({:change, tag(item, ~D[2026-12-01]), true})
        |> render_info({:change, {:price, item.id, "2026-12-01"}, "12,34"})

      assert MapSet.size(assigns(view).price_errors) == 0
    end
  end

  describe "the missing-price badge (S4)" do
    test "counts purchases with no amount and names them" do
      item = item!(%{})
      {:ok, _} = Purchasing.settle(%{item: item, period: ~D[2026-11-01]}, ~D[2026-11-10])

      view = mount_pending()

      assert assigns(view).missing_count == 1
      # The badge is a Button, so it is read off the tree rather than out of
      # `text/1`, which gathers `:text` nodes only.
      assert "1 price missing" in nav_labels(view)
    end

    test "is absent when every purchase has a price" do
      item = item!(%{})

      {:ok, _} =
        Purchasing.settle(%{item: item, period: ~D[2026-11-01]}, ~D[2026-11-10],
          amount_cents: 1000
        )

      refute Enum.any?(nav_labels(mount_pending()), &(&1 =~ "missing"))
    end

    test "is the way in to the missing prices screen" do
      item = item!(%{})
      {:ok, _} = Purchasing.settle(%{item: item, period: ~D[2026-11-01]}, ~D[2026-11-10])

      view = render_info(mount_pending(), {:tap, :open_missing_prices})

      assert navigated_to(view) == RegularPurchasesUi.MissingPricesScreen
    end
  end

  describe "the clock keeps moving (the root screen never re-mounts)" do
    # Android keeps the BEAM alive in the background and nothing re-mounts the
    # root screen, so a `today` read once at mount is simply wrong the next day.
    alias RegularPurchases.FakeClock

    test "a tick records the date it actually happened, not the launch date" do
      FakeClock.set(~D[2026-12-31])
      item = item!(%{name: "Omega3", anchor_period: ~D[2026-12-01]})

      view = mount_screen(PendingScreen, %{clock: FakeClock})

      assert assigns(view).today == ~D[2026-12-31]

      # The app sat in the background over new year.
      FakeClock.set(~D[2027-01-02])

      view = render_info(view, {:change, tag(item, ~D[2026-12-01]), true})

      assert [%Purchase{purchased_on: ~D[2027-01-02], period: ~D[2027-01-01]}] =
               Repo.all(Purchase)

      assert assigns(view).today == ~D[2027-01-02]
    end

    test "a fixed item still settles the period named on its line" do
      FakeClock.set(~D[2026-12-31])
      item = item!(%{name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-11-01]})

      view = mount_screen(PendingScreen, %{clock: FakeClock})
      FakeClock.set(~D[2027-01-02])

      render_info(view, {:change, tag(item, ~D[2026-11-01]), true})

      assert [%Purchase{period: ~D[2026-11-01], purchased_on: ~D[2027-01-02]}] =
               Repo.all(Purchase)
    end

    test "coming back to the foreground reloads, so the new month's lines appear" do
      FakeClock.set(~D[2026-12-31])
      item!(%{name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-12-01]})

      view = mount_screen(PendingScreen, %{clock: FakeClock})

      assert Enum.map(assigns(view).lines, & &1.period) == [~D[2026-12-01]]

      FakeClock.set(~D[2027-01-02])
      view = render_info(view, {:mob_device, :did_become_active})

      assert Enum.map(assigns(view).lines, & &1.period) == [~D[2026-12-01], ~D[2027-01-01]]
    end
  end

  describe "a filter whose place disappears" do
    test "falls back to showing everything, rather than an empty list" do
      {:ok, category} = Purchasing.create_category(%{name: "Farmacy"})
      item!(%{name: "Omega3", category_id: category.id})
      item!(%{name: "Walnuts"})

      view = render_info(mount_pending(), {:tap, {:filter, category.id}})

      assert Enum.map(assigns(view).lines, & &1.item.name) == ["Omega3"]

      {:ok, _} = Purchasing.delete_category(category)
      view = render_info(view, :purchasing_changed)

      assert assigns(view).category_id == nil
      assert Enum.map(assigns(view).lines, & &1.item.name) == ["Omega3", "Walnuts"]
    end
  end

  describe "navigation" do
    test "opens the history screen" do
      view = render_info(mount_pending(), {:tap, :open_history})

      assert navigated_to(view) == RegularPurchasesUi.HistoryScreen
    end

    test "opens the items screen" do
      view = render_info(mount_pending(), {:tap, :open_items})

      assert navigated_to(view) == RegularPurchasesUi.ItemsScreen
    end

    test "opens the places screen, handing it a way to report back" do
      view = render_info(mount_pending(), {:tap, :open_places})

      assert navigated_to(view) == RegularPurchasesUi.PlacesScreen
    end

    test "reloads when a screen above reports a change, since popping back does not re-mount" do
      item = item!(%{})
      view = mount_pending()

      assert [_one] = assigns(view).lines

      # Something settled this line while another screen was on top.
      {:ok, _} = Purchasing.settle(%{item: item, period: ~D[2026-12-01]}, @today)

      assert [_still_stale] = assigns(view).lines

      view = render_info(view, :purchasing_changed)

      assert assigns(view).lines == []
    end
  end

  describe "category filter chips (S6)" do
    setup do
      farmacy = category!("Farmacy")
      item!(%{name: "Omega3", category_id: farmacy.id})
      item!(%{name: "Walnuts"})

      %{farmacy: farmacy}
    end

    test "shows every category as a chip, plus All" do
      assert chip_labels(mount_pending()) == ["All", "Farmacy"]
    end

    test "picking a chip narrows the list to that place", %{farmacy: farmacy} do
      view = render_info(mount_pending(), {:tap, {:filter, farmacy.id}})

      assert Enum.map(assigns(view).lines, & &1.item.name) == ["Omega3"]
    end

    test "picking All again shows everything", %{farmacy: farmacy} do
      view =
        mount_pending()
        |> render_info({:tap, {:filter, farmacy.id}})
        |> render_info({:tap, {:filter, :all}})

      assert Enum.map(assigns(view).lines, & &1.item.name) == ["Omega3", "Walnuts"]
    end

    test "the chosen chip survives settling something", %{farmacy: farmacy} do
      item = Enum.find(Purchasing.list_items(), &(&1.category_id == farmacy.id))

      view =
        mount_pending()
        |> render_info({:tap, {:filter, farmacy.id}})
        |> render_info({:change, tag(item, ~D[2026-12-01]), true})

      assert assigns(view).category_id == farmacy.id
    end
  end
end
