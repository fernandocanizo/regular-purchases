defmodule RegularPurchasesUi.MissingPricesScreen do
  @moduledoc """
  The purchases that were ticked but never priced — the working surface for S4.

  > "I may be in the supermarket, for example, buying several things, and I may
  > not want to be bothered to enter the price right away."

  > "I will eventually fill the price data"

  The spec draws the consequence: the app has to make a missing price
  **visible**, not merely editable. History can edit any price, but finding the
  unpriced ones there means scrolling. This screen is nothing but them, so the
  job is finishable: a row leaves the list the moment it gets a price, and when
  the list empties the screen says so rather than showing an empty box.

  An empty submission is deliberately not an error. Leaving the field blank is
  the state the purchase is already in, so there is nothing to tell the user
  off about — they were looking and moved on.

  Zero, on the other hand, *is* a price. `RegularPurchasesUi.Money` parses `0`
  to `0` cents and only an empty field to `nil`, which is what keeps "free" and
  "not filled in yet" distinguishable — the reason `amount_cents` is nullable
  rather than defaulting to zero.
  """
  use Mob.Screen

  alias RegularPurchases.Purchasing
  alias RegularPurchasesUi.Money

  @impl Mob.Screen
  def mount(params, _session, socket) do
    socket =
      socket
      |> Mob.Socket.assign(
        notify: Map.get(params, :notify),
        drafts: %{},
        errors: MapSet.new()
      )
      |> load()

    {:ok, socket}
  end

  @impl Mob.Screen
  def render(assigns) do
    back = {self(), :back}

    ~MOB"""
    <Scroll background={:background}>
      <Column background={:background} padding={:space_md} fill_width={true}>
        <Text text="Missing prices" text_size={:"2xl"} text_color={:on_surface} />
        <Text text={subtitle(@purchases)} text_size={:sm} text_color={:muted} padding_bottom={12} />
        {body(assigns)}
        <Spacer size={24} />
        <Button text="Back" background={:surface} text_color={:on_surface} on_tap={back} />
      </Column>
    </Scroll>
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

    case {purchase, socket.assigns.drafts |> Map.get(id, "") |> Money.parse()} do
      # Blank is the state it is already in: nothing to save, nothing to scold.
      {_purchase, {:ok, nil}} ->
        {:noreply, socket}

      {%{} = purchase, {:ok, cents}} ->
        {:ok, _} = Purchasing.set_amount(purchase, cents)

        if socket.assigns.notify, do: send(socket.assigns.notify, :purchasing_changed)

        {:noreply, load(socket)}

      {_purchase, :error} ->
        {:noreply, Mob.Socket.update(socket, :errors, &MapSet.put(&1, id))}
    end
  end

  def handle_info({:tap, :back}, socket), do: {:noreply, Mob.Socket.pop_screen(socket)}

  def handle_info(_message, socket), do: {:noreply, socket}

  # ── loading ────────────────────────────────────────────────────────────────

  defp load(socket) do
    Mob.Socket.assign(socket, :purchases, Purchasing.missing_prices())
  end

  # ── pieces of the tree ─────────────────────────────────────────────────────

  defp subtitle([]), do: "Tick something without a price and it waits here."
  defp subtitle([_one]), do: "1 purchase waiting for its price."
  defp subtitle(purchases), do: "#{length(purchases)} purchases waiting for their price."

  defp body(%{purchases: []}) do
    ~MOB(<Text text="Every purchase has a price. Nothing to do here." text_color={:muted} />)
  end

  defp body(assigns) do
    %{
      type: :column,
      props: %{fill_width: true},
      children: Enum.map(assigns.purchases, &row(&1, assigns))
    }
  end

  defp row(purchase, assigns) do
    price = {self(), {:price, purchase.id}}
    wrong? = MapSet.member?(assigns.errors, purchase.id)

    ~MOB"""
    <Column id={"missing-" <> to_string(purchase.id)} fill_width={true}>
      <Row fill_width={true} padding={:space_sm}>
        <Column weight={1}>
          <Text text={purchase.item.name} text_color={:on_surface} max_lines={1} />
          <Text text={label(purchase)} text_size={:xs} text_color={:muted} />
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

  # Both dates, because they can differ: the period is what was settled, the
  # day is when it happened, and a bill paid late has two different months on
  # it. Without the period there is no way to tell two arrears apart.
  defp label(purchase) do
    Calendar.strftime(purchase.period, "%B %Y") <>
      " · bought " <> Calendar.strftime(purchase.purchased_on, "%-d %B")
  end
end
