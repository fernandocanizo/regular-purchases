defmodule RegularPurchasesUi.PendingScreen do
  @moduledoc """
  The home screen: everything still to buy or pay, and one tap to settle it.

  ## What the Mob component set forced

  There is no checkbox and no dropdown on Android — `deps/mob/priv/tags/android.txt`
  lists the tags, and `guides/events.md` says plainly that Mob "does not
  currently expose a core picker, menu, or segmented-control primitive". So the
  tick is a `<Toggle>` and the filter chips are buttons in a `<Wrap>`.

  ## Why every tag carries the period

  S5 means one item can own several lines at once: a gas bill behind by two
  months is `Gas — November` and `Gas — December`, side by side. An event tag
  of just the item id would be ambiguous between them, and a tag of the row's
  index would settle whatever slid into that position when the list changed
  under the finger. So tags are `{:settle, item_id, "2026-11-01"}` — the period
  as an ISO string rather than a `Date`, because a tag is matched by equality
  and a flat string is the simplest thing that is stable across renders.

  ## Dates, and why the clock is read again every time

  This screen is the root, and `guides/navigation.md` says a screen "stays alive
  with its state" — nothing ever re-mounts it. Android also keeps the BEAM
  running in the background. So a date read once in `mount/3` is wrong the next
  day: an app opened on 31 December and used on 2 January would record
  `purchased_on` as 31 December and never show January's lines.

  The mount param is therefore a *clock source*, not a date. `load/1` resolves
  it on every reload, and `:did_become_active` from `Mob.Device` triggers one
  when the app returns to the foreground. A `Date` may be passed instead of a
  module to freeze it, which is what most tests do.

  Today is also what is recorded as `purchased_on`: the line's period is the
  *obligation*, the day the purchase happened is today, and conflating them
  would file December's shopping under November.
  """
  use Mob.Screen

  alias RegularPurchases.Clock
  alias RegularPurchases.Purchasing
  alias RegularPurchasesUi.Money
  alias RegularPurchasesUi.PlaceFilter

  @impl Mob.Screen
  def mount(params, _session, socket) do
    subscribe_to_app_events()

    socket =
      socket
      |> Mob.Socket.assign(
        clock: Map.get(params, :clock) || Map.get(params, :today) || Clock,
        category_id: nil,
        prices: %{},
        price_errors: MapSet.new()
      )
      |> load()

    {:ok, socket}
  end

  # `Mob.Device` fans OS events out by category; `:app` carries
  # `:did_become_active`, which Android raises from `MainActivity.onResume`.
  # It is a GenServer that is not running under `Mob.ScreenCase`, so a test
  # mount must not die on its absence.
  defp subscribe_to_app_events do
    if Process.whereis(Mob.Device), do: Mob.Device.subscribe([:app])
  catch
    :exit, _not_running -> :ok
  end

  @impl Mob.Screen
  def render(assigns) do
    history = {self(), :open_history}
    menu = {self(), :open_menu}
    items = {self(), :open_items}
    places = {self(), :open_places}

    ~MOB"""
    <Scroll background={:background}>
      <Column background={:background} padding={:space_md} fill_width={true}>
        <Row fill_width={true}>
          <Column weight={1}>
            <Text text="Pending" text_size={:"2xl"} text_color={:on_surface} />
            <Text text={month_label(@today)} text_size={:sm} text_color={:muted} padding_bottom={4} />
          </Column>
          <Button
            text="⋯"
            fill_width={false}
            padding={:space_sm}
            background={:surface}
            text_color={:on_surface}
            on_tap={menu}
          />
        </Row>
        {badge(assigns)}
        <Spacer size={16} />
        {PlaceFilter.chips(@categories, @category_id, &{self(), {:filter, &1}})}
        <Spacer size={16} />
        {lines(assigns)}
        <Spacer size={24} />
        <Row fill_width={true}>
          <Button
            text="Items"
            weight={1}
            padding={:space_xs}
            background={:surface}
            text_color={:on_surface}
            on_tap={items}
          />
          <Spacer size={8} />
          <Button
            text="History"
            weight={1}
            padding={:space_xs}
            background={:surface}
            text_color={:on_surface}
            on_tap={history}
          />
          <Spacer size={8} />
          <Button
            text="Places"
            weight={1}
            padding={:space_xs}
            background={:surface}
            text_color={:on_surface}
            on_tap={places}
          />
        </Row>
      </Column>
    </Scroll>
    """
  end

  # ── events ─────────────────────────────────────────────────────────────────

  # ── the swipe, and why it is driven from Elixir ────────────────────────────
  #
  # `on_swipe_right` alone is a verdict with no visible run-up: it fires at
  # drag end, past a `minDistance` of 30dp hardcoded in the bridge
  # (`MobBridge.kt:4695`), which is reached almost as soon as a finger moves.
  # Nothing is drawn on the way there, so a tick cannot be aimed or called off.
  #
  # `on_touch` fixes that. It observes at Compose's Initial pass and never
  # consumes (`MobBridge.kt:4774`), so it reports the finger without taking the
  # gesture from anyone, and it is keyed on a constant, so the 60 Hz of
  # re-renders this causes cannot cancel it mid-drag.
  #
  # The row then follows the finger via `offset_x`, and the settle is decided
  # here, at `:up`, against @drag_commit_dp. One number drives both what is
  # drawn and what is committed, which is the point: the cue cannot promise
  # something the threshold would refuse.
  #
  # `on_swipe_right` stays, pointing at a handler that does nothing on purpose.
  # Declaring a horizontal-only swipe is what makes the bridge install
  # `detectHorizontalDragGestures`, and that detector claims the gesture once
  # it crosses slop horizontally (`MobBridge.kt:4723`), which is the only thing
  # keeping the enclosing `<Scroll>` from scrolling the list out from under a
  # sideways drag. Delete it and the list slides while the row does.
  @drag_slop_dp 8
  @drag_commit_dp 96
  @drag_max_dp 160

  @impl Mob.Screen
  def handle_info({:tap, {:filter, selection}}, socket) do
    {:noreply, socket |> Mob.Socket.assign(:category_id, selection) |> load()}
  end

  # The Items screen changed the place filter. The two screens show one
  # selection between them, so this screen adopts it rather than keeping a
  # second opinion about what the user is looking at.
  def handle_info({:filter_changed, selection}, socket) do
    {:noreply, socket |> Mob.Socket.assign(:category_id, selection) |> load()}
  end

  # A toggle that goes back to false is not an undo: the purchase is already a
  # row. Correcting a mistake is a deletion on the History screen, which is a
  # deliberate act rather than a stray finger.
  def handle_info({:change, {:settle, _item_id, _period}, false}, socket) do
    {:noreply, socket}
  end

  def handle_info({:change, {:settle, item_id, period}, true}, socket) do
    {:noreply, settle(socket, item_id, period)}
  end

  # Deliberately nothing. See the note above @drag_slop_dp: this handler exists
  # so that the horizontal detector is installed and wins the gesture from the
  # `<Scroll>`. The settle is decided at `:up`, from the distance actually
  # dragged, so acting here too would tick the line twice.
  def handle_info({:swipe_right, {:claim, _item_id, _period}}, socket) do
    {:noreply, socket}
  end

  def handle_info({:touch, {:drag, item_id, period}, %{phase: :down, x: x, y: y}}, socket) do
    drag = %{key: {item_id, period}, x0: x, y0: y, dx: 0.0, axis: :undecided}
    {:noreply, Mob.Socket.assign(socket, :drag, drag)}
  end

  def handle_info({:touch, {:drag, item_id, period}, %{phase: :move, x: x, y: y}}, socket) do
    {:noreply, drag_move(socket, {item_id, period}, x, y)}
  end

  def handle_info({:touch, {:drag, item_id, period}, %{phase: phase}}, socket)
      when phase in [:up, :cancel] do
    {:noreply, drag_end(socket, {item_id, period}, phase)}
  end

  # Mob has no menu primitive (`guides/events.md`: no "core picker, menu, or
  # segmented-control primitive"), so this is an action sheet. Its answers are
  # bare atoms, which is fine here and would not be for a list built from the
  # database — see the two different pickers on the item form.
  def handle_info({:tap, :open_menu}, socket) do
    {:noreply,
     Mob.Alert.action_sheet(socket,
       buttons: [
         [label: "About", action: :open_about],
         [label: "Cancel", style: :cancel]
       ]
     )}
  end

  def handle_info({:alert, :open_about}, socket) do
    {:noreply, push(socket, RegularPurchasesUi.AboutScreen)}
  end

  def handle_info({:tap, :open_history}, socket) do
    {:noreply, push(socket, RegularPurchasesUi.HistoryScreen)}
  end

  def handle_info({:tap, :open_missing_prices}, socket) do
    {:noreply, push(socket, RegularPurchasesUi.MissingPricesScreen)}
  end

  def handle_info({:tap, :open_items}, socket) do
    {:noreply, push(socket, RegularPurchasesUi.ItemsScreen)}
  end

  def handle_info({:tap, :open_places}, socket) do
    {:noreply, push(socket, RegularPurchasesUi.PlacesScreen)}
  end

  # A screen above changed something and popped. Nothing re-mounts this screen
  # (see `guides/navigation.md`: screens "stay alive with their state"), so a
  # stale list is the default unless the screen above says so.
  def handle_info(:purchasing_changed, socket) do
    {:noreply, load(socket)}
  end

  # Back in the foreground, possibly days later: the date and the lines both
  # need rereading. See the moduledoc on why nothing re-mounts.
  def handle_info({:mob_device, :did_become_active}, socket) do
    {:noreply, load(socket)}
  end

  def handle_info({:change, {:price, item_id, period}, text}, socket) do
    key = {item_id, period}

    socket =
      socket
      |> Mob.Socket.update(:prices, &Map.put(&1, key, text))
      |> Mob.Socket.update(:price_errors, &MapSet.delete(&1, key))

    {:noreply, socket}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  # ── the drag ───────────────────────────────────────────────────────────────

  # `on_touch` does not consume, so this also sees the start of every vertical
  # scroll. Deciding the axis once, at slop, and then holding that decision is
  # what stops a scroll from nudging rows sideways on the way past.
  defp drag_move(%{assigns: %{drag: %{key: key} = drag}} = socket, key, x, y) do
    case axis(drag.axis, x - drag.x0, y - drag.y0) do
      :undecided ->
        socket

      :vertical ->
        Mob.Socket.assign(socket, :drag, %{drag | axis: :vertical, dx: 0.0})

      :horizontal ->
        Mob.Socket.assign(socket, :drag, %{drag | axis: :horizontal, dx: clamp(x - drag.x0)})
    end
  end

  # A move for a row that is not the one being dragged: a second finger, or a
  # message that outlived its drag.
  defp drag_move(socket, _key, _x, _y), do: socket

  defp axis(:horizontal, _dx, _dy), do: :horizontal
  defp axis(:vertical, _dx, _dy), do: :vertical

  defp axis(:undecided, dx, dy) do
    cond do
      abs(dx) < @drag_slop_dp and abs(dy) < @drag_slop_dp -> :undecided
      abs(dx) > abs(dy) -> :horizontal
      true -> :vertical
    end
  end

  # Only a right-swipe settles, so leftward travel is not a negative offset,
  # it is no offset: the row has nothing to reveal on that side.
  defp clamp(dx) when dx <= 0, do: 0.0
  defp clamp(dx), do: min(dx, @drag_max_dp) * 1.0

  defp drag_end(%{assigns: %{drag: %{key: key, axis: :horizontal, dx: dx}}} = socket, key, :up)
       when dx >= @drag_commit_dp do
    {item_id, period} = key
    socket |> Mob.Socket.assign(:drag, nil) |> settle(item_id, period)
  end

  # Everything else lets go: short of the threshold, the wrong axis, or a
  # cancel. `load/1` clears the offset too, so a settle cannot leave a row
  # parked off to the side.
  defp drag_end(%{assigns: %{drag: %{key: key}}} = socket, key, _phase) do
    Mob.Socket.assign(socket, :drag, nil)
  end

  defp drag_end(socket, _key, _phase), do: socket

  defp row_offset(%{drag: %{key: key, axis: :horizontal, dx: dx}}, key), do: dx
  defp row_offset(_assigns, _key), do: 0.0

  # ── settling ───────────────────────────────────────────────────────────────

  defp settle(socket, item_id, period) do
    key = {item_id, period}
    typed = Map.get(socket.assigns.prices, key, "")

    with {:ok, amount_cents} <- Money.parse(typed),
         %{} = line <- find_line(socket, item_id, period),
         {:ok, _purchase} <-
           Purchasing.settle(line, read_today(socket), amount_cents: amount_cents) do
      socket
      |> Mob.Socket.update(:prices, &Map.delete(&1, key))
      |> load()
    else
      :error -> Mob.Socket.update(socket, :price_errors, &MapSet.put(&1, key))
      # A line that is no longer outstanding (a double tap, a stale frame) and
      # a changeset error both mean: change nothing, show what is true now.
      _gone_or_invalid -> load(socket)
    end
  end

  # Every screen above this one is handed the same two things: a way to report a
  # change back (nothing re-mounts on pop) and the date this screen is working
  # from, so a test that fixes `today` fixes it for the whole stack.
  defp push(socket, screen) do
    Mob.Socket.push_screen(socket, screen, %{
      notify: self(),
      today: read_today(socket),
      category_id: socket.assigns.category_id
    })
  end

  defp find_line(socket, item_id, period) do
    Enum.find(socket.assigns.lines, fn line ->
      line.item.id == item_id and Date.to_iso8601(line.period) == period
    end)
  end

  defp load(socket) do
    categories = Purchasing.list_categories()

    category_id = PlaceFilter.keep(socket.assigns.category_id, categories)
    opts = PlaceFilter.query_opts(category_id)
    today = read_today(socket)

    Mob.Socket.assign(socket,
      today: today,
      category_id: category_id,
      lines: Purchasing.outstanding(today, opts),
      categories: categories,
      missing_count: Purchasing.count_missing_prices(),
      drag: nil
    )
  end

  # The clock source is a module on device and usually a frozen `Date` in tests.
  defp read_today(%{assigns: %{clock: %Date{} = frozen}}), do: frozen
  defp read_today(%{assigns: %{clock: module}}), do: module.today()

  # ── pieces of the tree ─────────────────────────────────────────────────────

  defp badge(%{missing_count: 0}), do: %{type: :column, props: %{}, children: []}

  defp badge(assigns) do
    label =
      case assigns.missing_count do
        1 -> "1 price missing"
        n -> "#{n} prices missing"
      end

    tap = {self(), :open_missing_prices}

    ~MOB"""
    <Button
      text={label}
      background={:surface}
      text_color={:error}
      text_size={:sm}
      padding={:space_sm}
      fill_width={false}
      corner_radius={:radius_pill}
      on_tap={tap}
    />
    """
  end

  defp lines(%{lines: []} = assigns) do
    text = if assigns.categories == [], do: "Nothing pending.", else: "Nothing pending here."

    ~MOB(<Text text={text} text_color={:muted} padding={:space_md} />)
  end

  defp lines(assigns) do
    %{
      type: :column,
      props: %{fill_width: true},
      children: Enum.map(assigns.lines, &row(&1, assigns))
    }
  end

  defp row(line, assigns) do
    period = Date.to_iso8601(line.period)
    key = {line.item.id, period}
    settle_tag = {self(), {:settle, line.item.id, period}}
    price_tag = {self(), {:price, line.item.id, period}}
    claim_tag = {self(), {:claim, line.item.id, period}}
    touch_tag = {self(), {:drag, line.item.id, period}, moves: true, delta: 2}
    wrong? = MapSet.member?(assigns.price_errors, key)
    offset = row_offset(assigns, key)

    ~MOB"""
    <Column id={"line-" <> to_string(line.item.id) <> "-" <> period} fill_width={true}>
      <Box
        fill_width={true}
        background={strip_color(offset)}
        on_swipe_right={claim_tag}
        on_touch={touch_tag}
      >
        <Row fill_width={true} padding={:space_sm}>
          <Text
            text={reveal_label(offset)}
            text_size={:sm}
            text_color={cue_color(offset)}
            max_lines={1}
          />
        </Row>
        <Row fill_width={true} padding={:space_sm} offset_x={offset} background={row_color(offset)}>
          <Column weight={1}>
            <Text text={line.item.name} text_size={:base} text_color={:on_surface} max_lines={1} />
            <Text text={subtitle(line)} text_size={:xs} text_color={:muted} />
          </Column>
          <TextField
            value={Map.get(assigns.prices, key, "")}
            placeholder="Price"
            keyboard={:decimal}
            text_align={:right}
            border_color={if wrong?, do: :error, else: :border}
            width={110}
            on_change={price_tag}
          />
          <Spacer size={8} />
          <Toggle value={false} on_change={settle_tag} />
        </Row>
      </Box>
      <Text
        :if={wrong?}
        text="Check the price — cents are the smallest unit."
        text_size={:xs}
        text_color={:error}
        padding_left={8}
        padding_right={8}
        padding_bottom={4}
      />
      <Divider />
    </Column>
    """
  end

  # The cue behind the row. It says which of the two things a release will do,
  # so the threshold is never a guess. Everything here reads @drag_commit_dp,
  # the same number `drag_end/3` commits on: the words, the strip, the lift and
  # the contrast all turn on the one boundary, so nothing can promise a tick
  # the threshold would refuse.
  defp reveal_label(offset) when offset >= @drag_commit_dp, do: "Release to tick"
  defp reveal_label(_short), do: "Keep sliding"

  # The strip revealed behind the row. It lives on the stationary `<Box>`
  # rather than on a layer of its own, because the Box is already exactly the
  # row's size: a separate reveal node would have to be told to match a height
  # it cannot know. At rest it is the page colour, so a row that is not being
  # dragged looks untouched.
  defp strip_color(offset) when offset >= @drag_commit_dp, do: :primary
  defp strip_color(+0.0), do: :background
  defp strip_color(_sliding), do: :surface

  # Contrast against whatever the strip just became.
  defp cue_color(offset) when offset >= @drag_commit_dp, do: :on_primary
  defp cue_color(_short), do: :muted

  # The row itself lifts while it travels. It has to stay opaque whatever the
  # colour, or the strip and the cue show through the thing sliding over them.
  defp row_color(+0.0), do: :background
  defp row_color(_moving), do: :surface_raised

  # The period is what is being settled, and S5 makes it the thing that
  # distinguishes two lines of the same item, so it is never hidden. The place
  # of purchase rides along because that is how the user thinks about the list.
  defp subtitle(line) do
    case line.item.category do
      %{name: name} -> month_label(line.period) <> " · " <> name
      _uncategorised -> month_label(line.period)
    end
  end

  defp month_label(%Date{} = date), do: Calendar.strftime(date, "%B %Y")
end
