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
  defp claim_tag(item, period), do: {:claim, item.id, Date.to_iso8601(period)}
  defp drag_tag(item, period), do: {:drag, item.id, Date.to_iso8601(period)}

  defp touch(view, item, period, phase, x, y \\ 0.0) do
    payload = %{phase: phase, x: x, y: y, pointer_id: 1, width: 400.0, height: 60.0}
    render_info(view, {:touch, drag_tag(item, period), payload})
  end

  # The content row is the only one carrying `offset_x`; the cue behind it and
  # the nav row have none, so this picks out exactly the rows that move.
  defp offsets(view) do
    view |> find_all(:row) |> Enum.map(& &1.props[:offset_x]) |> Enum.reject(&is_nil/1)
  end

  # One `:box` per line: the stationary wrapper that carries the strip colour.
  defp strips(view), do: view |> find_all(:box) |> Enum.map(& &1.props[:background])

  # `navigated_to/1` returns only the destination screen, so the params a push
  # carries have to be read off the nav action itself.
  defp pushed_params(view) do
    {:push, _dest, params} = Map.get(view.socket.__mob__, :nav_action)
    params
  end

  defp moving_rows(view) do
    view
    |> find_all(:row)
    |> Enum.filter(&is_number(&1.props[:offset_x]))
    |> Enum.map(& &1.props[:background])
  end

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

    test "the bare swipe no longer settles: it only claims the gesture (S7)" do
      item = item!(%{name: "Omega3"})

      view = render_info(mount_pending(), {:swipe_right, claim_tag(item, ~D[2026-12-01])})

      # The handler exists so the bridge installs its horizontal detector and
      # the enclosing Scroll loses the gesture. Settling is the drag's job, so
      # that one number decides both the cue and the commit.
      assert [%{period: ~D[2026-12-01]}] = assigns(view).lines
      assert Repo.all(Purchase) == []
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

    test "shows every category as a chip, between All and the unclassified one" do
      assert chip_labels(mount_pending()) == ["All", "Farmacy", "Sin clasificar"]
    end

    test "the unclassified chip narrows to the things with no place at all" do
      view = render_info(mount_pending(), {:tap, {:filter, :none}})

      assert Enum.map(assigns(view).lines, & &1.item.name) == ["Walnuts"]
    end

    # `nil` is "everything" and `:none` is "the ones with no place". Two
    # different questions, so two different values.
    test "unclassified is not the same selection as All" do
      everything = render_info(mount_pending(), {:tap, {:filter, nil}})
      unclassified = render_info(mount_pending(), {:tap, {:filter, :none}})

      assert Enum.map(assigns(everything).lines, & &1.item.name) == ["Omega3", "Walnuts"]
      assert Enum.map(assigns(unclassified).lines, & &1.item.name) == ["Walnuts"]
    end

    test "picking a chip narrows the list to that place", %{farmacy: farmacy} do
      view = render_info(mount_pending(), {:tap, {:filter, farmacy.id}})

      assert Enum.map(assigns(view).lines, & &1.item.name) == ["Omega3"]
    end

    test "picking All again shows everything", %{farmacy: farmacy} do
      view =
        mount_pending()
        |> render_info({:tap, {:filter, farmacy.id}})
        |> render_info({:tap, {:filter, nil}})

      assert Enum.map(assigns(view).lines, & &1.item.name) == ["Omega3", "Walnuts"]
    end

    test "the selection is handed to the screens this one opens", %{farmacy: farmacy} do
      view =
        mount_pending()
        |> render_info({:tap, {:filter, farmacy.id}})
        |> render_info({:tap, :open_items})

      assert pushed_params(view).category_id == farmacy.id
    end

    test "a filter chosen on the Items screen is adopted here", %{farmacy: farmacy} do
      view = render_info(mount_pending(), {:filter_changed, farmacy.id})

      assert assigns(view).category_id == farmacy.id
      assert Enum.map(assigns(view).lines, & &1.item.name) == ["Omega3"]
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

  describe "sliding a line sideways (S7)" do
    test "the row follows the finger once the drag is clearly sideways" do
      item = item!(%{name: "Omega3"})

      view = mount_pending()
      assert offsets(view) == [0.0]

      view = touch(view, item, ~D[2026-12-01], :down, 10.0)
      view = touch(view, item, ~D[2026-12-01], :move, 70.0)

      assert offsets(view) == [60.0]
    end

    test "nothing moves before the finger has travelled past the slop" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 10.0)
        |> touch(item, ~D[2026-12-01], :move, 14.0)

      assert offsets(view) == [0.0]
      assert assigns(view).drag.axis == :undecided
    end

    # on_touch observes without consuming, so it sees the beginning of every
    # vertical scroll as well. Without this the list would nudge rows sideways
    # on the way past.
    test "a drag that starts downwards is ignored for the rest of the gesture" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 10.0, 10.0)
        |> touch(item, ~D[2026-12-01], :move, 12.0, 90.0)

      assert assigns(view).drag.axis == :vertical
      assert offsets(view) == [0.0]

      # Even a later, decisively sideways move does not revive it.
      view = touch(view, item, ~D[2026-12-01], :move, 300.0, 90.0)

      assert offsets(view) == [0.0]
    end

    test "leftward travel is no offset, because only a right-swipe settles" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 200.0)
        |> touch(item, ~D[2026-12-01], :move, 100.0)

      assert offsets(view) == [0.0]
    end

    test "the row stops at the maximum however far the finger goes" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 0.0)
        |> touch(item, ~D[2026-12-01], :move, 5000.0)

      assert offsets(view) == [160.0]
    end

    test "releasing past the threshold settles the line" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 0.0)
        |> touch(item, ~D[2026-12-01], :move, 120.0)
        |> touch(item, ~D[2026-12-01], :up, 120.0)

      assert assigns(view).lines == []
      assert [%Purchase{period: ~D[2026-12-01]}] = Repo.all(Purchase)
    end

    # The whole point of the animation: a tick can be called off part-way.
    test "sliding back before letting go calls the tick off" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 0.0)
        |> touch(item, ~D[2026-12-01], :move, 140.0)
        |> touch(item, ~D[2026-12-01], :move, 20.0)
        |> touch(item, ~D[2026-12-01], :up, 20.0)

      assert [%{period: ~D[2026-12-01]}] = assigns(view).lines
      assert Repo.all(Purchase) == []
      assert offsets(view) == [0.0]
    end

    test "releasing short of the threshold settles nothing and snaps back" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 0.0)
        |> touch(item, ~D[2026-12-01], :move, 95.0)
        |> touch(item, ~D[2026-12-01], :up, 95.0)

      assert Repo.all(Purchase) == []
      assert offsets(view) == [0.0]
    end

    test "a cancelled gesture settles nothing, even past the threshold" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 0.0)
        |> touch(item, ~D[2026-12-01], :move, 150.0)
        |> touch(item, ~D[2026-12-01], :cancel, 150.0)

      assert Repo.all(Purchase) == []
      assert offsets(view) == [0.0]
    end

    test "the cue says which of the two things letting go will do" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 0.0)
        |> touch(item, ~D[2026-12-01], :move, 50.0)

      assert text(view) =~ "Keep sliding"
      refute text(view) =~ "Release to tick"

      view = touch(view, item, ~D[2026-12-01], :move, 120.0)

      assert text(view) =~ "Release to tick"
      refute text(view) =~ "Keep sliding"
    end

    # One item can own several outstanding lines (S5), so the drag is keyed by
    # item and period together. Dragging one must not drag its sibling.
    test "only the row being dragged moves" do
      item = item!(%{name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-11-01]})

      view = mount_pending()

      assert [%{period: ~D[2026-11-01]}, %{period: ~D[2026-12-01]}] = assigns(view).lines

      view =
        view
        |> touch(item, ~D[2026-11-01], :down, 0.0)
        |> touch(item, ~D[2026-11-01], :move, 120.0)

      assert Enum.sort(offsets(view)) == [0.0, 120.0]
    end

    test "settling through a drag clears the offset, leaving no row parked aside" do
      item = item!(%{name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-11-01]})

      view =
        mount_pending()
        |> touch(item, ~D[2026-11-01], :down, 0.0)
        |> touch(item, ~D[2026-11-01], :move, 120.0)
        |> touch(item, ~D[2026-11-01], :up, 120.0)

      assert assigns(view).drag == nil
      assert offsets(view) == [0.0]
    end

    test "a row at rest is not tinted at all" do
      item!(%{name: "Omega3"})

      view = mount_pending()

      assert strips(view) == [:background]
      assert moving_rows(view) == [:background]
    end

    test "the strip colours and the row lifts as soon as it starts moving" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 0.0)
        |> touch(item, ~D[2026-12-01], :move, 40.0)

      assert strips(view) == [:surface]
      assert moving_rows(view) == [:surface_raised]
    end

    test "crossing the threshold turns the strip, and the cue takes its contrast" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 0.0)
        |> touch(item, ~D[2026-12-01], :move, 120.0)

      assert strips(view) == [:primary]
      assert moving_rows(view) == [:surface_raised]

      cue = find(view, :text, text: "Release to tick")
      assert cue.props[:text_color] == :on_primary
    end

    test "sliding back below the threshold takes the highlight away again" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 0.0)
        |> touch(item, ~D[2026-12-01], :move, 120.0)
        |> touch(item, ~D[2026-12-01], :move, 40.0)

      assert strips(view) == [:surface]
      assert find(view, :text, text: "Keep sliding").props[:text_color] == :muted
    end

    test "letting go leaves no row tinted" do
      item = item!(%{name: "Omega3"})

      view =
        mount_pending()
        |> touch(item, ~D[2026-12-01], :down, 0.0)
        |> touch(item, ~D[2026-12-01], :move, 60.0)
        |> touch(item, ~D[2026-12-01], :up, 60.0)

      assert strips(view) == [:background]
      assert moving_rows(view) == [:background]
    end

    test "only the row being dragged is highlighted" do
      item = item!(%{name: "Gas", schedule_kind: :fixed, anchor_period: ~D[2026-11-01]})

      view =
        mount_pending()
        |> touch(item, ~D[2026-11-01], :down, 0.0)
        |> touch(item, ~D[2026-11-01], :move, 120.0)

      assert Enum.sort(strips(view)) == [:background, :primary]
      assert Enum.sort(moving_rows(view)) == [:background, :surface_raised]
    end

    test "a drag carries the price typed into the row, as the toggle does" do
      item = item!(%{name: "Omega3"})

      mount_pending()
      |> render_info({:change, {:price, item.id, "2026-12-01"}, "1.234,56"})
      |> touch(item, ~D[2026-12-01], :down, 0.0)
      |> touch(item, ~D[2026-12-01], :move, 120.0)
      |> touch(item, ~D[2026-12-01], :up, 120.0)

      assert [%Purchase{amount_cents: 123_456}] = Repo.all(Purchase)
    end
  end

  describe "the top-right menu" do
    test "offers About, and nothing else" do
      view = render_info(mount_pending(), {:tap, :open_menu})

      labels = alerts(view) |> List.last() |> Map.get(:buttons) |> Enum.map(& &1[:label])

      assert labels == ["About", "Cancel"]
    end

    test "choosing About opens it" do
      view =
        mount_pending()
        |> render_info({:tap, :open_menu})
        |> render_info({:alert, :open_about})

      assert navigated_to(view) == RegularPurchasesUi.AboutScreen
    end

    # Mob has no menu primitive, so the trigger is an ordinary button. It must
    # not be mistaken for a filter chip or a nav button by anything reading the
    # tree, including these tests.
    test "the trigger sits outside the chip row and the nav row" do
      assert "⋯" in nav_labels(mount_pending())
    end
  end
end
