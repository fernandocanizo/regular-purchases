defmodule RegularPurchasesUi.HistoryScreen do
  @moduledoc """
  What was bought, grouped by the period it covers, with the price editable.

  ## Grouped by period, not by the day it was paid

  S5 is the reason: spend is attributed to the period it covers, not the day it
  left the account, which is what keeps a month-to-month comparison honest. So
  November's gas bill paid on 5 December appears under **November**, with
  "5 December" written on the row as the day it actually happened. Grouping by
  `purchased_on` would quietly move arrears into the month they were cleared and
  make every late payment look like a spike.

  The period total counts only the purchases that have a price. A partly priced
  month is still worth seeing, and `Purchasing.period_total/1` returns 0 rather
  than `nil` so a month where nothing is priced yet reads as "nothing counted"
  rather than "no data".

  ## Editing

  A price commits on keyboard return, not on every keystroke: half a typed
  number is not an amount, and writing on each change would store `1` on the way
  to `12,50`. An unreadable price leaves the stored value alone and marks the
  row.

  Deleting a purchase lives here rather than on Pending. Untoggling a tick is a
  stray finger; removing a row from the record is a decision, and it is asked
  about.

  ## Paging

  `<LazyList>` builds only the visible rows, but Mob has no LiveView-style
  `stream`: the list lives in assigns, so its length is the app's memory. Rows
  arrive a page at a time, and `on_end_reached` fires on Android every time the
  last row comes back into view (`guides/components.md`), so the handler has to
  be idempotent — it stops at the point the database runs out.
  """
  use Mob.Screen

  alias RegularPurchases.Purchasing
  alias RegularPurchasesUi.Money

  @default_page_size 40

  @impl Mob.Screen
  def mount(params, _session, socket) do
    socket =
      socket
      |> Mob.Socket.assign(
        notify: Map.get(params, :notify),
        page_size: Map.get(params, :page_size, @default_page_size),
        purchases: [],
        exhausted: false,
        drafts: %{},
        errors: MapSet.new(),
        pending_delete: nil
      )
      |> load_page()

    {:ok, socket}
  end

  @impl Mob.Screen
  def render(assigns) do
    back = {self(), :back}
    more = {self(), :load_more}

    ~MOB"""
    <Column background={:background} padding={:space_md} fill_width={true}>
      <Text text="History" text_size={:"2xl"} text_color={:on_surface} />
      <Text
        text="Grouped by the period each purchase covers, not the day it was paid."
        text_size={:sm}
        text_color={:muted}
        padding_bottom={12}
      />
      {body(assigns, more)}
      <Spacer size={16} />
      <Button text="Back" background={:surface} text_color={:on_surface} on_tap={back} />
    </Column>
    """
  end

  # ── events ─────────────────────────────────────────────────────────────────

  @impl Mob.Screen
  def handle_info({:change, {:price, id}, text}, socket) do
    socket =
      socket
      |> Mob.Socket.update(:drafts, &Map.put(&1, id, text))
      |> Mob.Socket.update(:errors, &MapSet.delete(&1, id))

    {:noreply, socket}
  end

  def handle_info({:submit, {:price, id}}, socket) do
    purchase = Enum.find(socket.assigns.purchases, &(&1.id == id))
    typed = Map.get(socket.assigns.drafts, id, "")

    case {purchase, Money.parse(typed)} do
      {%{} = purchase, {:ok, cents}} ->
        {:ok, _} = Purchasing.set_amount(purchase, cents)

        {:noreply, socket |> notify_below() |> reload()}

      {_purchase, :error} ->
        {:noreply, Mob.Socket.update(socket, :errors, &MapSet.put(&1, id))}

      {nil, _parsed} ->
        {:noreply, socket}
    end
  end

  def handle_info({:tap, {:delete, id}}, socket) do
    purchase = Enum.find(socket.assigns.purchases, &(&1.id == id))

    socket =
      socket
      |> Mob.Socket.assign(:pending_delete, id)
      |> Mob.Alert.alert(
        title: "Remove #{purchase.item.name}?",
        message: "The period it settled becomes outstanding again.",
        buttons: [
          [label: "Delete", style: :destructive, action: :confirm_delete],
          [label: "Keep", style: :cancel]
        ]
      )

    {:noreply, socket}
  end

  def handle_info({:alert, :confirm_delete}, socket) do
    purchase =
      Enum.find(socket.assigns.purchases, &(&1.id == socket.assigns.pending_delete))

    if purchase, do: {:ok, _} = Purchasing.delete_purchase(purchase)

    socket = Mob.Socket.assign(socket, :pending_delete, nil)

    {:noreply, socket |> notify_below() |> reload()}
  end

  def handle_info({:alert, :dismiss}, socket) do
    {:noreply, Mob.Socket.assign(socket, :pending_delete, nil)}
  end

  # Android re-fires on_end_reached every time the last row comes back into
  # view, so this has to be safe to run again with nothing left to load.
  def handle_info({:tap, :load_more}, socket) do
    if socket.assigns.exhausted do
      {:noreply, socket}
    else
      {:noreply, load_page(socket)}
    end
  end

  def handle_info({:tap, :back}, socket), do: {:noreply, Mob.Socket.pop_screen(socket)}

  def handle_info(_message, socket), do: {:noreply, socket}

  # ── loading ────────────────────────────────────────────────────────────────

  defp load_page(socket) do
    page =
      Purchasing.history(
        limit: socket.assigns.page_size,
        offset: length(socket.assigns.purchases)
      )

    socket
    |> Mob.Socket.update(:purchases, &(&1 ++ page))
    |> Mob.Socket.assign(:exhausted, length(page) < socket.assigns.page_size)
    |> seed_drafts(page)
    |> group()
  end

  # Reloading keeps the number of rows already on screen, so correcting a price
  # does not collapse the list back to the first page under the user's finger.
  defp reload(socket) do
    loaded = length(socket.assigns.purchases)

    socket
    |> Mob.Socket.assign(:purchases, Purchasing.history(limit: loaded))
    |> then(&seed_drafts(&1, &1.assigns.purchases))
    |> group()
  end

  defp seed_drafts(socket, purchases) do
    Mob.Socket.update(socket, :drafts, fn drafts ->
      Enum.reduce(purchases, drafts, fn purchase, acc ->
        Map.put(acc, purchase.id, Money.format(purchase.amount_cents))
      end)
    end)
  end

  # The period totals are computed here, not in `render/1`. `usage-rules.md`
  # says to keep `render/1` pure, and it is called after every callback: a
  # total computed in the heading meant one query per period on screen for
  # every keystroke in a price field.
  defp group(socket) do
    groups =
      socket.assigns.purchases
      |> Enum.group_by(& &1.period)
      |> Enum.sort_by(fn {period, _} -> Date.to_gregorian_days(period) end, :desc)

    totals = Map.new(groups, fn {period, _} -> {period, Purchasing.period_total(period)} end)

    Mob.Socket.assign(socket, groups: groups, totals: totals)
  end

  defp notify_below(socket) do
    if socket.assigns.notify, do: send(socket.assigns.notify, :purchasing_changed)

    socket
  end

  # ── pieces of the tree ─────────────────────────────────────────────────────

  defp body(%{groups: []}, _more) do
    ~MOB(<Text text="Nothing bought yet." text_color={:muted} />)
  end

  defp body(assigns, more) do
    children = Enum.flat_map(assigns.groups, &group_nodes(&1, assigns))

    %{
      type: :lazy_list,
      props: %{id: :history, fill_width: true, weight: 1, on_end_reached: more},
      children: children
    }
  end

  defp group_nodes({period, purchases}, assigns) do
    total = Map.get(assigns.totals, period, 0)

    [heading(period, total) | Enum.map(purchases, &row(&1, assigns))]
  end

  defp heading(period, total) do
    ~MOB"""
    <Row id={"head-" <> Date.to_iso8601(period)} fill_width={true} padding_top={12}>
      <Text text={month_label(period)} weight={1} text_size={:sm} text_color={:primary} />
      <Text text={Money.format(total)} text_size={:sm} text_color={:primary} />
    </Row>
    """
  end

  defp row(purchase, assigns) do
    price = {self(), {:price, purchase.id}}
    delete = {self(), {:delete, purchase.id}}
    wrong? = MapSet.member?(assigns.errors, purchase.id)

    ~MOB"""
    <Column id={"purchase-" <> to_string(purchase.id)} fill_width={true}>
      <Row fill_width={true} padding={:space_sm}>
        <Column weight={1}>
          <Text text={purchase.item.name} text_color={:on_surface} max_lines={1} />
          <Text text={day_label(purchase)} text_size={:xs} text_color={:muted} />
        </Column>
        <TextField
          value={Map.get(assigns.drafts, purchase.id, "")}
          placeholder="Price"
          keyboard={:decimal}
          text_align={:right}
          width={110}
          border_color={if wrong?, do: :error, else: :border}
          on_change={price}
          on_submit={price}
        />
        <Spacer size={8} />
        <Button
          text="×"
          fill_width={false}
          padding={:space_sm}
          background={:surface}
          text_color={:error}
          on_tap={delete}
        />
      </Row>
      <Text
        :if={wrong?}
        text="Check the price — cents are the smallest unit."
        text_size={:xs}
        text_color={:error}
        padding_left={8}
        padding_bottom={4}
      />
      <Divider />
    </Column>
    """
  end

  # The day it actually happened, plus where it was bought. The period is
  # already the group heading, so repeating it on every row would be noise.
  defp day_label(purchase) do
    day = Calendar.strftime(purchase.purchased_on, "%-d %B")

    case purchase.item.category do
      %{name: name} -> day <> " · " <> name
      _uncategorised -> day
    end
  end

  defp month_label(%Date{} = date), do: Calendar.strftime(date, "%B %Y")
end
