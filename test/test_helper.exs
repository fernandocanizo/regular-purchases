# The Repo resolves its database path from MOB_DATA_DIR, falling back to $HOME
# (see RegularPurchases.Repo.init/2). Unset, a test run would write app.db into
# the developer's home directory, so point it at a scratch directory outside the
# worktree and remove it when the run ends.
data_dir =
  Path.join(System.tmp_dir!(), "regular_purchases_test_#{System.unique_integer([:positive])}")

System.put_env("MOB_DATA_DIR", data_dir)
System.at_exit(fn _status -> File.rm_rf(data_dir) end)

# Ecto logs every statement at :debug; that noise buries real failures.
Logger.configure(level: :warning)

{:ok, _} = Application.ensure_all_started(:ecto_sqlite3)

migrations = Application.app_dir(:regular_purchases, "priv/repo/migrations")

# Migrate on a normal pool first: the sandbox pool intercepts checkouts, and
# Ecto.Migrator cannot open its own transaction through it.
{:ok, pid} = RegularPurchases.Repo.start_link()
Ecto.Migrator.run(RegularPurchases.Repo, migrations, :up, all: true)
Supervisor.stop(pid)

# Now reopen the migrated database behind the sandbox, so every test runs in a
# transaction that is rolled back afterwards.
Application.put_env(:regular_purchases, RegularPurchases.Repo, pool: Ecto.Adapters.SQL.Sandbox)
{:ok, _} = RegularPurchases.Repo.start_link()
Ecto.Adapters.SQL.Sandbox.mode(RegularPurchases.Repo, :manual)

ExUnit.start()
