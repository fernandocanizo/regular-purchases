defmodule RegularPurchasesUi.ItemsScreen do
  @moduledoc """
  The things bought again and again: what they are, and how to change them.

  Retired items sit in their own section rather than disappearing. S3's
  `active` flag exists so retiring preserves purchase history, and a list that
  hid retired items entirely would leave the user no way to bring one back.

  Retiring is the only way to remove something here, by the user's decision of
  2026-12-16. `Purchasing.delete_item/1` still exists and still refuses with
  `{:error, :has_purchases}` — `purchases.item_id` cascades, so deleting a
  bought-from item would silently destroy its history — but no screen offers
  it. The consequence is deliberate and worth knowing: a mistyped item cannot
  be erased, only retired, so it stays in the Retired section for good.
  """
  use Mob.Screen

  alias RegularPurchases.Purchasing
  alias RegularPurchasesUi.PlaceFilter

  @impl Mob.Screen
  def mount(params, _session, socket) do
    socket =
      socket
      |> Mob.Socket.assign(
        notify: Map.get(params, :notify),
        today: Map.get(params, :today),
        category_id: Map.get(params, :category_id)
      )
      |> load()

    {:ok, socket}
  end

  @impl Mob.Screen
  def render(assigns) do
    add = {self(), :add}
    back = {self(), :back}

    ~MOB"""
    <Scroll background={:background}>
      <Column background={:background} padding={:space_md} fill_width={true}>
        <Text text="Items" text_size={:"2xl"} text_color={:on_surface} />
        <Text
          text="Things you buy again and again."
          text_size={:sm}
          text_color={:muted}
          padding_bottom={12}
        />
        <Button text="Add an item" on_tap={add} />
        <Spacer size={16} />
        {PlaceFilter.chips(@categories, @category_id, &{self(), {:filter, &1}})}
        <Spacer size={16} />
        {section(assigns.active, assigns.retired)}
        {retired_section(assigns.retired)}
        <Spacer size={24} />
        <Button text="Back" background={:surface} text_color={:on_surface} on_tap={back} />
      </Column>
    </Scroll>
    """
  end

  # ── events ─────────────────────────────────────────────────────────────────

  @impl Mob.Screen
  def handle_info({:tap, :add}, socket), do: {:noreply, open_form(socket, nil)}

  def handle_info({:tap, {:open, id}}, socket), do: {:noreply, open_form(socket, id)}

  def handle_info({:tap, {:retire, id}}, socket) do
    {:ok, _} = socket |> item(id) |> Purchasing.retire_item()

    {:noreply, changed(socket)}
  end

  def handle_info({:tap, {:restore, id}}, socket) do
    {:ok, _} = socket |> item(id) |> Purchasing.restore_item()

    {:noreply, changed(socket)}
  end

  # The form reports here, and this has to go further down: Pending is below and
  # nothing re-mounts on the way back, so a newly added item would not appear
  # there until something else happened to reload it.
  def handle_info(:purchasing_changed, socket), do: {:noreply, changed(socket)}

  def handle_info({:tap, {:filter, selection}}, socket) do
    socket = socket |> Mob.Socket.assign(:category_id, selection) |> load()
    tell_below(socket, {:filter_changed, socket.assigns.category_id})

    {:noreply, socket}
  end

  def handle_info({:tap, :back}, socket), do: {:noreply, Mob.Socket.pop_screen(socket)}

  def handle_info(_message, socket), do: {:noreply, socket}

  # ── helpers ────────────────────────────────────────────────────────────────

  defp open_form(socket, id) do
    params = %{notify: self(), today: socket.assigns.today, item_id: id}

    Mob.Socket.push_screen(socket, RegularPurchasesUi.ItemFormScreen, params)
  end

  defp item(socket, id) do
    Enum.find(socket.assigns.active ++ socket.assigns.retired, &(&1.id == id))
  end

  defp changed(socket) do
    tell_below(socket, :purchasing_changed)

    load(socket)
  end

  # Nothing re-mounts on pop (see `guides/navigation.md`), so a screen that
  # changes something the one below is showing has to say so.
  defp tell_below(socket, message) do
    if socket.assigns.notify, do: send(socket.assigns.notify, message)
  end

  defp load(socket) do
    categories = Purchasing.list_categories()
    category_id = PlaceFilter.keep(socket.assigns.category_id, categories)
    opts = [include_inactive: true] ++ PlaceFilter.query_opts(category_id)

    {active, retired} =
      opts
      |> Purchasing.list_items()
      |> Enum.split_with(& &1.active)

    Mob.Socket.assign(socket,
      active: active,
      retired: retired,
      categories: categories,
      category_id: category_id
    )
  end

  # ── pieces of the tree ─────────────────────────────────────────────────────

  defp section([], []) do
    ~MOB(<Text text="Nothing here yet. Add the first thing you buy regularly." text_color={:muted} />)
  end

  defp section([], _retired) do
    ~MOB(<Text text="Nothing active. Restore one below, or add another." text_color={:muted} />)
  end

  defp section(items, _retired) do
    %{type: :column, props: %{fill_width: true}, children: Enum.map(items, &row(&1, :active))}
  end

  defp retired_section([]), do: %{type: :column, props: %{}, children: []}

  defp retired_section(items) do
    %{
      type: :column,
      props: %{fill_width: true},
      children: [
        %{type: :spacer, props: %{size: 24}, children: []},
        %{
          type: :text,
          props: %{text: "Retired", text_size: :sm, text_color: :muted, padding_bottom: 4},
          children: []
        }
        | Enum.map(items, &row(&1, :retired))
      ]
    }
  end

  defp row(item, state) do
    open = {self(), {:open, item.id}}
    toggle = {self(), {if(state == :active, do: :retire, else: :restore), item.id}}
    toggle_label = if state == :active, do: "Retire", else: "Restore"

    ~MOB"""
    <Column id={"item-" <> to_string(item.id)} fill_width={true}>
      <Row fill_width={true} padding={:space_sm}>
        <Column weight={1} on_tap={open}>
          <Text text={item.name} text_color={:on_surface} max_lines={1} />
          <Text text={summary(item)} text_size={:xs} text_color={:muted} />
        </Column>
        <Button
          text={toggle_label}
          fill_width={false}
          padding={:space_sm}
          text_size={:sm}
          background={:surface}
          text_color={:on_surface}
          on_tap={toggle}
        />
      </Row>
      <Divider />
    </Column>
    """
  end

  # The two things that decide an item's behaviour, said in the list so the
  # user does not have to open each one to remember which is which.
  defp summary(item) do
    [kind_label(item.schedule_kind), period_label(item.period_months), place_label(item.category)]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" · ")
  end

  defp kind_label(:fixed), do: "Fixed schedule"
  defp kind_label(:consumable), do: "Consumable"

  defp period_label(1), do: "every month"
  defp period_label(n), do: "every #{n} months"

  defp place_label(%{name: name}), do: name
  defp place_label(_none), do: nil
end
