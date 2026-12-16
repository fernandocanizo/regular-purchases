defmodule RegularPurchasesUi.AboutScreen do
  @moduledoc """
  What this app is, and which build of it you are holding.

  The version comes from `RegularPurchases.Version`, which reads what the
  compiler recorded, so the number on this screen is the number of the code
  running behind it rather than a string someone remembered to update.
  """
  use Mob.Screen

  alias RegularPurchases.Version

  @impl Mob.Screen
  def mount(params, _session, socket) do
    {:ok, Mob.Socket.assign(socket, notify: Map.get(params, :notify))}
  end

  @impl Mob.Screen
  def render(_assigns) do
    back = {self(), :back}

    ~MOB"""
    <Scroll background={:background}>
      <Column background={:background} padding={:space_md} fill_width={true}>
        <Text text="About" text_size={:"2xl"} text_color={:on_surface} />
        <Spacer size={16} />
        <Text text="Regular Purchases" text_size={:lg} text_color={:on_surface} />
        <Text
          text={"Version " <> version()}
          text_size={:sm}
          text_color={:muted}
          padding_bottom={16}
        />
        <Text
          text="A checklist for the things you buy again and again, and a record of what they cost."
          text_size={:sm}
          text_color={:on_surface}
        />
        <Spacer size={16} />
        <Text
          text="Months are buckets. A bill is counted in the month it covers, not the day it was paid, so what you spent in a month stays true however late you pay."
          text_size={:sm}
          text_color={:muted}
        />
        <Spacer size={24} />
        <Button text="Back" background={:surface} text_color={:on_surface} on_tap={back} />
      </Column>
    </Scroll>
    """
  end

  @impl Mob.Screen
  def handle_info({:tap, :back}, socket), do: {:noreply, Mob.Socket.pop_screen(socket)}

  def handle_info(_message, socket), do: {:noreply, socket}

  # Read at render rather than stored at mount, so a hot-loaded build reports
  # itself without the screen having to be re-opened.
  defp version, do: Version.current()
end
