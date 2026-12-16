defmodule RegularPurchasesUi.PlacesScreen do
  @moduledoc """
  The places things are bought — the categories S6 filters by.

  > "in general the filters are associated to the place where I buy the stuff,
  > so if I'm going to the farmacy, I'd like to only see the things that can be
  > bought in a farmacy"

  Spec §5 lists four screens and this is not one of them, which is an omission
  rather than a decision: without somewhere to create a category, the Pending
  screen's filter chips are permanently empty and the item form's category
  field has nothing to offer. Kept deliberately small for that reason — a list,
  a name field, rename and delete.

  Deleting a place leaves its items behind, uncategorised. The foreign key is
  `ON DELETE SET NULL`, so dropping a filter chip never takes the things you
  buy with it. It still asks first, because a place in use is not obviously
  disposable.

  ## Telling the screen below

  `guides/navigation.md` says a screen that is popped back to "stays alive with
  their state", and `Mob.Screen` has no appear or resume callback. So a screen
  that changes data has to say so: the pusher passes its pid as `notify`, and
  this screen sends `:purchasing_changed` after every write. Without it the
  Pending screen's chips would still show the categories as they were when it
  was first mounted.
  """
  use Mob.Screen

  alias RegularPurchases.Purchasing

  @impl Mob.Screen
  def mount(params, _session, socket) do
    socket =
      socket
      |> Mob.Socket.assign(
        notify: Map.get(params, :notify),
        new_name: "",
        error: nil,
        editing: nil,
        editing_name: "",
        pending_delete: nil
      )
      |> load()

    {:ok, socket}
  end

  @impl Mob.Screen
  def render(assigns) do
    back = {self(), :back}
    add = {self(), :add}
    new_name = {self(), :new_name}

    ~MOB"""
    <Scroll background={:background}>
      <Column background={:background} padding={:space_md} fill_width={true}>
        <Text text="Places" text_size={:"2xl"} text_color={:on_surface} />
        <Text
          text="Where you buy things. Used to filter the pending list."
          text_size={:sm}
          text_color={:muted}
          padding_bottom={12}
        />
        <Row fill_width={true}>
          <TextField
            value={@new_name}
            placeholder="Farmacy, dry fruits, utilities…"
            weight={1}
            on_change={new_name}
            on_submit={add}
          />
          <Spacer size={8} />
          <Button text="Add" fill_width={false} padding={:space_sm} on_tap={add} />
        </Row>
        <Text
          :if={@error}
          text={@error}
          text_size={:xs}
          text_color={:error}
          padding_top={4}
        />
        <Spacer size={16} />
        {place_list(assigns)}
        <Spacer size={24} />
        <Button
          text="Back"
          background={:surface}
          text_color={:on_surface}
          on_tap={back}
        />
      </Column>
    </Scroll>
    """
  end

  # ── events ─────────────────────────────────────────────────────────────────

  @impl Mob.Screen
  def handle_info({:change, :new_name, text}, socket) do
    {:noreply, Mob.Socket.assign(socket, new_name: text, error: nil)}
  end

  def handle_info({:change, :editing_name, text}, socket) do
    {:noreply, Mob.Socket.assign(socket, :editing_name, text)}
  end

  def handle_info({:tap, :add}, socket) do
    case String.trim(socket.assigns.new_name) do
      "" ->
        {:noreply, Mob.Socket.assign(socket, :error, "A place needs a name.")}

      name ->
        {:ok, _} = Purchasing.create_category(%{name: name})

        {:noreply, socket |> Mob.Socket.assign(new_name: "", error: nil) |> changed()}
    end
  end

  def handle_info({:tap, {:edit, id}}, socket) do
    category = Enum.find(socket.assigns.categories, &(&1.id == id))

    {:noreply, Mob.Socket.assign(socket, editing: id, editing_name: category.name)}
  end

  def handle_info({:tap, :cancel_edit}, socket) do
    {:noreply, Mob.Socket.assign(socket, editing: nil, editing_name: "")}
  end

  def handle_info({:tap, :save_edit}, socket) do
    category = Enum.find(socket.assigns.categories, &(&1.id == socket.assigns.editing))

    case String.trim(socket.assigns.editing_name) do
      "" ->
        {:noreply, Mob.Socket.assign(socket, :error, "A place needs a name.")}

      name ->
        {:ok, _} = Purchasing.update_category(category, %{name: name})

        {:noreply, socket |> Mob.Socket.assign(editing: nil, editing_name: "") |> changed()}
    end
  end

  # An alert answer is a bare atom, so which place is going is kept on the
  # socket rather than carried in the action.
  def handle_info({:tap, {:delete, id}}, socket) do
    category = Enum.find(socket.assigns.categories, &(&1.id == id))

    socket =
      socket
      |> Mob.Socket.assign(:pending_delete, id)
      |> Mob.Alert.alert(
        title: "Delete #{category.name}?",
        message: "Items bought there stay, without a place.",
        buttons: [
          [label: "Delete", style: :destructive, action: :confirm_delete],
          [label: "Keep", style: :cancel]
        ]
      )

    {:noreply, socket}
  end

  def handle_info({:alert, :confirm_delete}, socket) do
    category = Enum.find(socket.assigns.categories, &(&1.id == socket.assigns.pending_delete))

    if category do
      {:ok, _} = Purchasing.delete_category(category)
    end

    {:noreply, socket |> Mob.Socket.assign(:pending_delete, nil) |> changed()}
  end

  def handle_info({:alert, :dismiss}, socket) do
    {:noreply, Mob.Socket.assign(socket, :pending_delete, nil)}
  end

  def handle_info({:tap, :back}, socket) do
    {:noreply, Mob.Socket.pop_screen(socket)}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  # ── helpers ────────────────────────────────────────────────────────────────

  defp changed(socket) do
    if socket.assigns.notify, do: send(socket.assigns.notify, :purchasing_changed)

    load(socket)
  end

  defp load(socket) do
    Mob.Socket.assign(socket, :categories, Purchasing.list_categories())
  end

  # ── pieces of the tree ─────────────────────────────────────────────────────

  defp place_list(%{categories: []}) do
    ~MOB(<Text text="No places yet. Add one above." text_color={:muted} />)
  end

  defp place_list(assigns) do
    %{
      type: :column,
      props: %{fill_width: true},
      children: Enum.map(assigns.categories, &place_row(&1, assigns.editing, assigns.editing_name))
    }
  end

  defp place_row(category, editing, editing_name) when category.id == editing do
    save = {self(), :save_edit}
    cancel = {self(), :cancel_edit}
    change = {self(), :editing_name}

    ~MOB"""
    <Column id={"place-" <> to_string(category.id)} fill_width={true} padding={:space_sm}>
      <TextField value={editing_name} fill_width={true} on_change={change} on_submit={save} />
      <Spacer size={8} />
      <Row fill_width={true}>
        <Button text="Save" weight={1} padding={:space_sm} on_tap={save} />
        <Spacer size={8} />
        <Button
          text="Cancel"
          weight={1}
          padding={:space_sm}
          background={:surface}
          text_color={:on_surface}
          on_tap={cancel}
        />
      </Row>
      <Divider />
    </Column>
    """
  end

  defp place_row(category, _editing, _editing_name) do
    edit = {self(), {:edit, category.id}}
    delete = {self(), {:delete, category.id}}

    ~MOB"""
    <Column id={"place-" <> to_string(category.id)} fill_width={true}>
      <Row fill_width={true} padding={:space_sm}>
        <Text text={category.name} weight={1} text_color={:on_surface} max_lines={1} />
        <Button
          text="Rename"
          fill_width={false}
          padding={:space_sm}
          text_size={:sm}
          background={:surface}
          text_color={:on_surface}
          on_tap={edit}
        />
        <Spacer size={8} />
        <Button
          text="Delete"
          fill_width={false}
          padding={:space_sm}
          text_size={:sm}
          background={:surface}
          text_color={:error}
          on_tap={delete}
        />
      </Row>
      <Divider />
    </Column>
    """
  end
end
