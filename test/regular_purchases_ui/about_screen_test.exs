defmodule RegularPurchasesUi.AboutScreenTest do
  use Mob.ScreenCase, async: false

  alias RegularPurchasesUi.AboutScreen

  setup tags do
    RegularPurchases.DataCase.setup_sandbox(tags)
  end

  test "renders a tree the native layer can draw" do
    assert_renderable(mount_screen(AboutScreen))
  end

  test "says what the app is" do
    body = text(mount_screen(AboutScreen))

    assert body =~ "Regular Purchases"
    assert body =~ "buy again and again"
  end

  # The point of the screen: knowing which build you are holding.
  test "shows the version the code was actually compiled as" do
    assert text(mount_screen(AboutScreen)) =~ "Version " <> RegularPurchases.Version.current()
  end

  test "the version is the one written in mix.exs, not a second copy" do
    mix_version =
      "mix.exs"
      |> File.read!()
      |> then(&Regex.run(~r/version:\s*"([^"]+)"/, &1))
      |> Enum.at(1)

    assert RegularPurchases.Version.current() == mix_version
    assert text(mount_screen(AboutScreen)) =~ "Version " <> mix_version
  end

  test "has a way back" do
    view = render_info(mount_screen(AboutScreen), {:tap, :back})

    assert navigated_to(view) == {:pop}
  end
end
