defmodule RegularPurchases.DataCase do
  @moduledoc """
  Test case for anything that touches the database.

  Each test runs inside a sandbox transaction that is rolled back afterwards,
  so tests never see each other's rows. SQLite is opened with `pool_size: 1`
  by `RegularPurchases.Repo.init/2`, so these cases are not `async`.
  """
  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox

  using do
    quote do
      import Ecto.Query, only: [from: 2]
      import RegularPurchases.DataCase

      alias RegularPurchases.Repo
    end
  end

  setup tags do
    setup_sandbox(tags)
  end

  @doc """
  Check out a sandboxed connection for this test and give it back afterwards.

  Public because screen tests need it too, and they cannot `use` this template:
  they already `use Mob.ScreenCase`, and ExUnit allows one case template per
  module. They call this from their own `setup` block instead, so there is still
  one definition of how a test gets a database.

  `shared: true` for a non-async test puts the connection in the process
  dictionary of every process, which is what lets a screen callback — or
  anything `Mob.Socket.start_async/3` spawns — see the same transaction.
  """
  @spec setup_sandbox(map()) :: :ok
  def setup_sandbox(tags) do
    pid = Sandbox.start_owner!(RegularPurchases.Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(pid) end)
    :ok
  end

  @doc "The errors on a changeset, as a map of field to messages."
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
