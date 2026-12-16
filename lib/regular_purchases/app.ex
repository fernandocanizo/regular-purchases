defmodule RegularPurchases.App do
  @moduledoc "Application entry point for RegularPurchases."

  use Mob.App

  @impl Mob.App
  def navigation(_platform) do
    stack(:main, root: RegularPurchasesUi.PendingScreen)
  end

  @impl Mob.App
  def on_start do
    # Configure BEAM's DNS path so Req / Finch / Mint / `gen_tcp:connect/3`
    # with a hostname work on iOS without per-host setup. Flips the lookup
    # chain from the iOS-broken `:native` (inet_gethost port program) path
    # to `[:file, :dns]` and seeds Google + Cloudflare as fallback
    # nameservers. Override with `nameservers:` if you need to (corporate
    # resolver, Quad9, etc.) — see `Mob.DNS.configure_pure_beam/1`.
    #
    # For hosts that need Apple's resolver (VPN-pushed DNS, mDNS,
    # captive portals, search-domain expansion) call `Mob.DNS.resolve/1`
    # for those specific hostnames here too. Both paths compose.
    Mob.DNS.configure_pure_beam()

    {:ok, _} = Application.ensure_all_started(:ecto_sqlite3)
    {:ok, _} = RegularPurchases.Repo.start_link()
    Ecto.Migrator.with_repo(RegularPurchases.Repo, fn repo ->
      Ecto.Migrator.run(repo, migrations_dir(), :up, all: true)
    end)

    restore_theme()
    Mob.Screen.start_root(RegularPurchasesUi.PendingScreen)
    # Development distribution for `mix mob.connect`. No `:cookie`: the node
    # uses the private per-app cookie that `mix mob.deploy` hands to the app.
    Mob.Dist.ensure_started(node: :"regular_purchases_android@127.0.0.1")
  end

  # The light/dark choice the user made lives in Mob.State, which `use Mob.App`
  # has already started by the time on_start/0 runs. It is restored here rather
  # than in a screen's mount, so the choice survives whichever screen happens to
  # be the root and is applied before the first frame is drawn.
  defp restore_theme do
    case Mob.State.get(:theme, :dark) do
      :light -> Mob.Theme.set(Mob.Theme.Light)
      _dark -> Mob.Theme.set(Mob.Theme.Dark)
    end
  end

  # Returns the path to the migrations directory for the current environment.
  #
  # WHY NOT Application.app_dir/2?
  #
  # Application.app_dir(app, "priv/repo/migrations") calls :code.priv_dir(app)
  # under the hood. That works in a normal `mix run` dev environment where the
  # app lives in $OTP_ROOT/lib/APP-VERSION/ebin/.
  #
  # On Android and iOS, Mob deploys .beam files to a flat -pa directory with no
  # versioned lib structure, so :code.priv_dir/1 returns {error, bad_name}.
  # Ecto.Migrator.run/3 silently finds zero migrations and logs "Migrations
  # already up" — tables are never created and any query against them crashes
  # the screen GenServer, making the screen appear frozen.
  #
  # The fix: mob_beam.c/mob_beam.m set MOB_BEAMS_DIR=beams_dir before erl_start.
  # The deployer pushes priv/ into beams_dir/priv/ and runs chmod -R 755 on it
  # (mkdir-as-root creates system:system drwxrwx--x dirs that the app process
  # can traverse but not list, breaking Path.wildcard). Here we read MOB_BEAMS_DIR
  # and pass the explicit path to Ecto.Migrator.run/4.
  defp migrations_dir do
    case System.get_env("MOB_BEAMS_DIR") do
      nil       -> Application.app_dir(:regular_purchases, "priv/repo/migrations")
      beams_dir -> Path.join([beams_dir, "priv", "repo", "migrations"])
    end
  end
end
