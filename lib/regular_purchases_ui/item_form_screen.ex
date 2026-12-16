defmodule RegularPurchasesUi.ItemFormScreen do
  @moduledoc """
  Add or change one item: name, place, period, kind, start month, active.

  ## Two different pickers, for one reason

  Mob has no dropdown — `guides/events.md` says it "does not currently expose a
  core picker, menu, or segmented-control primitive" — so S1's "deployable menu
  with number representing months" has to be built. The two menus here use
  different primitives on purpose:

    * **Period** is an `Mob.Alert.action_sheet/2`. Twelve options, fixed at
      compile time, so the answer atoms (`:period_1` … `:period_12`) are too.
    * **Place** is a `<Sheet>` of buttons. The number of places is unbounded,
      and an action sheet answers with an atom, so one row per place would mean
      minting an atom per database row. A sheet row's tag is an ordinary term,
      so `{:pick_place, id}` costs nothing.

  ## The start month

  `anchor_period` is required by the schema and appears in no screen in spec
  §5, which would leave it stuck at whatever the form defaulted to. It defaults
  to the current month and is only shown for a `:fixed` item, because that is
  the only kind where it is load-bearing: it decides which months a bimonthly
  bill actually falls on, and — since the user's decision of 2026-12-16 —
  editing the period re-derives the whole track from it. For a `:consumable`
  the first purchase makes it irrelevant.
  """
  use Mob.Screen

  alias RegularPurchases.Clock
  alias RegularPurchases.Purchasing

  @max_period_months 12
  @period_actions Map.new(1..@max_period_months, fn n -> {:"period_#{n}", n} end)

  @impl Mob.Screen
  def mount(params, _session, socket) do
    today = Map.get(params, :today) || Clock.today()
    item = params |> Map.get(:item_id) |> load_item()

    socket =
      Mob.Socket.assign(socket,
        notify: Map.get(params, :notify),
        today: today,
        item: item,
        name: if(item, do: item.name, else: ""),
        category_id: if(item, do: item.category_id),
        period_months: if(item, do: item.period_months, else: 1),
        schedule_kind: if(item, do: item.schedule_kind, else: :consumable),
        anchor_period: if(item, do: item.anchor_period, else: Date.beginning_of_month(today)),
        active: if(item, do: item.active, else: true),
        categories: Purchasing.list_categories(),
        place_sheet: false,
        error: nil
      )

    {:ok, socket}
  end

  @impl Mob.Screen
  def render(assigns) do
    name = {self(), :name}
    save = {self(), :save}
    cancel = {self(), :cancel}
    period = {self(), :choose_period}
    place = {self(), :choose_place}
    active = {self(), :toggle_active}

    ~MOB"""
    <Scroll background={:background}>
      <Column background={:background} padding={:space_md} fill_width={true}>
        <Text text={title(@item)} text_size={:"2xl"} text_color={:on_surface} padding_bottom={12} />
        <Text text="Name" text_size={:sm} text_color={:muted} padding_bottom={4} />
        <TextField
          value={@name}
          placeholder="Omega3, gas bill, walnuts…"
          fill_width={true}
          on_change={name}
        />
        <Spacer size={16} />
        <Text text="Place" text_size={:sm} text_color={:muted} padding_bottom={4} />
        <Button
          text={place_label(assigns)}
          background={:surface_raised}
          text_color={:on_surface}
          on_tap={place}
        />
        <Spacer size={16} />
        <Text text="How often" text_size={:sm} text_color={:muted} padding_bottom={4} />
        <Button
          text={period_label(@period_months)}
          background={:surface_raised}
          text_color={:on_surface}
          on_tap={period}
        />
        <Spacer size={16} />
        <Text text="Kind" text_size={:sm} text_color={:muted} padding_bottom={4} />
        <Row fill_width={true}>
          {kind_tab("Consumable", :consumable, @schedule_kind)}
          <Spacer size={8} />
          {kind_tab("Fixed schedule", :fixed, @schedule_kind)}
        </Row>
        <Text text={kind_help(@schedule_kind)} text_size={:xs} text_color={:muted} padding_top={4} />
        {anchor_field(assigns)}
        <Spacer size={16} />
        <Toggle value={@active} label="Active" text="Active" on_change={active} />
        <Text
          text="A retired item owes nothing and keeps every purchase recorded against it."
          text_size={:xs}
          text_color={:muted}
          padding_top={4}
        />
        <Text :if={@error} text={@error} text_size={:sm} text_color={:error} padding_top={12} />
        <Spacer size={24} />
        <Row fill_width={true}>
          <Button text="Save" weight={1} on_tap={save} />
          <Spacer size={8} />
          <Button
            text="Cancel"
            weight={1}
            background={:surface}
            text_color={:on_surface}
            on_tap={cancel}
          />
        </Row>
        {place_sheet(assigns)}
      </Column>
    </Scroll>
    """
  end

  # ── events ─────────────────────────────────────────────────────────────────

  @impl Mob.Screen
  def handle_info({:change, :name, text}, socket) do
    {:noreply, Mob.Socket.assign(socket, name: text, error: nil)}
  end

  def handle_info({:change, :toggle_active, value}, socket) do
    {:noreply, Mob.Socket.assign(socket, :active, value)}
  end

  def handle_info({:tap, {:kind, kind}}, socket) do
    {:noreply, Mob.Socket.assign(socket, :schedule_kind, kind)}
  end

  def handle_info({:tap, :choose_period}, socket) do
    buttons =
      Enum.map(1..@max_period_months, fn n ->
        [label: period_label(n), action: :"period_#{n}"]
      end)

    {:noreply,
     Mob.Alert.action_sheet(socket,
       title: "How often?",
       buttons: buttons ++ [[label: "Cancel", style: :cancel]]
     )}
  end

  def handle_info({:alert, action}, socket) when is_map_key(@period_actions, action) do
    {:noreply, Mob.Socket.assign(socket, :period_months, Map.fetch!(@period_actions, action))}
  end

  def handle_info({:tap, :choose_place}, socket) do
    {:noreply, Mob.Socket.assign(socket, :place_sheet, true)}
  end

  def handle_info({:tap, {:pick_place, id}}, socket) do
    {:noreply, Mob.Socket.assign(socket, category_id: id, place_sheet: false)}
  end

  def handle_info({:dismiss, :place_sheet}, socket) do
    {:noreply, Mob.Socket.assign(socket, :place_sheet, false)}
  end

  def handle_info({:tap, :anchor_back}, socket) do
    {:noreply, shift_anchor(socket, -1)}
  end

  def handle_info({:tap, :anchor_forward}, socket) do
    {:noreply, shift_anchor(socket, 1)}
  end

  def handle_info({:tap, :save}, socket), do: save(socket)

  def handle_info({:tap, :cancel}, socket) do
    {:noreply, Mob.Socket.pop_screen(socket)}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  # ── saving ─────────────────────────────────────────────────────────────────

  defp save(socket) do
    case String.trim(socket.assigns.name) do
      "" ->
        {:noreply, Mob.Socket.assign(socket, :error, "An item needs a name.")}

      name ->
        write(socket, attrs(socket, name))
    end
  end

  defp attrs(socket, name) do
    %{
      name: name,
      category_id: socket.assigns.category_id,
      period_months: socket.assigns.period_months,
      schedule_kind: socket.assigns.schedule_kind,
      anchor_period: socket.assigns.anchor_period,
      active: socket.assigns.active
    }
  end

  defp write(socket, attrs) do
    result =
      case socket.assigns.item do
        nil -> Purchasing.create_item(attrs)
        item -> Purchasing.update_item(item, attrs)
      end

    case result do
      {:ok, _item} ->
        if socket.assigns.notify, do: send(socket.assigns.notify, :purchasing_changed)

        {:noreply, Mob.Socket.pop_screen(socket)}

      {:error, changeset} ->
        {:noreply, Mob.Socket.assign(socket, :error, first_error(changeset))}
    end
  end

  defp first_error(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {message, _opts} -> message end)
    |> Enum.map(fn {field, [message | _]} -> "#{field} #{message}" end)
    |> List.first()
    |> Kernel.||("That could not be saved.")
  end

  defp shift_anchor(socket, months) do
    Mob.Socket.update(socket, :anchor_period, &Date.shift(&1, month: months))
  end

  defp load_item(nil), do: nil
  defp load_item(id), do: Purchasing.get_item(id)

  # ── pieces of the tree ─────────────────────────────────────────────────────

  defp title(nil), do: "New item"
  defp title(_item), do: "Edit item"

  defp kind_tab(label, kind, active) do
    {bg, fg} = if kind == active, do: {:primary, :on_primary}, else: {:surface, :on_surface}
    tap = {self(), {:kind, kind}}

    ~MOB"""
    <Button
      text={label}
      background={bg}
      text_color={fg}
      text_size={:sm}
      padding={:space_sm}
      weight={1}
      on_tap={tap}
    />
    """
  end

  defp kind_help(:consumable),
    do: "The clock restarts when you buy it, so buying late just moves the next one later."

  defp kind_help(:fixed),
    do:
      "The company keeps billing on its own cycle whether or not you paid, so unpaid months pile up."

  # Only shown for a :fixed item: for a consumable the first purchase makes the
  # anchor irrelevant, and a field that stops mattering is a field that
  # misleads.
  defp anchor_field(%{schedule_kind: :consumable}), do: %{type: :column, props: %{}, children: []}

  defp anchor_field(assigns) do
    back = {self(), :anchor_back}
    forward = {self(), :anchor_forward}

    ~MOB"""
    <Column fill_width={true}>
      <Spacer size={16} />
      <Text text="Starts" text_size={:sm} text_color={:muted} padding_bottom={4} />
      <Row fill_width={true}>
        <Button
          text="−"
          fill_width={false}
          padding={:space_sm}
          background={:surface}
          text_color={:on_surface}
          on_tap={back}
        />
        <Text
          text={month_label(@anchor_period)}
          weight={1}
          text_align="center"
          text_color={:on_surface}
        />
        <Button
          text="+"
          fill_width={false}
          padding={:space_sm}
          background={:surface}
          text_color={:on_surface}
          on_tap={forward}
        />
      </Row>
      <Text
        text="The month its cycle starts. Changing how often a fixed item is billed re-derives every period from the month it starts, so unpaid months can appear."
        text_size={:xs}
        text_color={:muted}
        padding_top={4}
      />
    </Column>
    """
  end

  defp place_sheet(%{place_sheet: false}), do: %{type: :column, props: %{}, children: []}

  defp place_sheet(assigns) do
    dismiss = {self(), :place_sheet}

    rows =
      [place_button("No place", nil, assigns.category_id)] ++
        Enum.map(assigns.categories, &place_button(&1.name, &1.id, assigns.category_id))

    hint =
      if assigns.categories == [],
        do: [
          %{
            type: :text,
            props: %{
              text: "Add places on the Places screen, reached from Pending.",
              text_size: :xs,
              text_color: :muted,
              padding_top: 8
            },
            children: []
          }
        ],
        else: []

    %{
      type: :sheet,
      props: %{id: "place-sheet", detents: [:medium], on_dismiss: dismiss},
      children: [
        %{
          type: :column,
          props: %{padding: :space_md, fill_width: true},
          children:
            [
              %{
                type: :text,
                props: %{
                  text: "Place",
                  text_size: :lg,
                  text_color: :on_surface,
                  padding_bottom: 8
                },
                children: []
              }
            ] ++ rows ++ hint
        }
      ]
    }
  end

  defp place_button(label, id, chosen) do
    {bg, fg} = if id == chosen, do: {:primary, :on_primary}, else: {:surface, :on_surface}
    tap = {self(), {:pick_place, id}}

    ~MOB"""
    <Button text={label} background={bg} text_color={fg} padding={:space_sm} on_tap={tap} />
    """
  end

  defp place_label(assigns) do
    case Enum.find(assigns.categories, &(&1.id == assigns.category_id)) do
      %{name: name} -> name
      nil -> "No place"
    end
  end

  defp period_label(1), do: "Every month"
  defp period_label(n), do: "Every #{n} months"

  defp month_label(%Date{} = date), do: Calendar.strftime(date, "%B %Y")
end
