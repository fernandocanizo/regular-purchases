defmodule RegularPurchases.SqliteAffinityTest do
  @moduledoc """
  Proof for Risk R1 in the design spec: money must be an integer column.

  The spec reached this conclusion by reading `ecto_sqlite3`'s source and
  SQLite's datatype documentation, explicitly *not* by executing anything. This
  test closes that gap against the SQLite that `exqlite` actually bundles, and
  stands afterwards as a regression guard: if someone later "simplifies"
  `amount_cents` into a `DECIMAL` column, these assertions say why that loses
  money.

  It characterises SQLite, not our own code, so there is no meaningful RED step
  to observe first.
  """
  use ExUnit.Case, async: true

  alias Exqlite.Sqlite3

  setup do
    {:ok, conn} = Sqlite3.open(":memory:")
    on_exit(fn -> Sqlite3.close(conn) end)
    {:ok, conn: conn}
  end

  defp query!(conn, sql) do
    {:ok, stmt} = Sqlite3.prepare(conn, sql)
    {:ok, rows} = Sqlite3.fetch_all(conn, stmt)
    :ok = Sqlite3.release(conn, stmt)
    rows
  end

  describe "DECIMAL columns (what ecto_sqlite3 declares for :decimal)" do
    test "take NUMERIC affinity, which rewrites exact decimal text", %{conn: conn} do
      :ok = Sqlite3.execute(conn, "CREATE TABLE d (amount DECIMAL)")

      # Exactly what the adapter writes: Decimal.to_string/2 output, as text.
      :ok = Sqlite3.execute(conn, "INSERT INTO d (amount) VALUES ('123.45')")
      :ok = Sqlite3.execute(conn, "INSERT INTO d (amount) VALUES ('500.00')")

      assert [[type_1], [type_2]] = query!(conn, "SELECT typeof(amount) FROM d")

      # The text never survives as text. This is SQLite affinity rule 5, not a
      # quirk of the adapter.
      assert type_1 == "real", "expected '123.45' to be coerced to REAL, got #{type_1}"
      assert type_2 == "integer", "expected '500.00' to be coerced to INTEGER, got #{type_2}"

      # And the scale is gone: "500.00" comes back as the integer 500, so the
      # distinction between 500 pesos and 500.00 pesos is unrecoverable.
      assert [[123.45], [500]] = query!(conn, "SELECT amount FROM d")
    end

    test "make SUM inexact, which is how a monthly total goes wrong", %{conn: conn} do
      :ok = Sqlite3.execute(conn, "CREATE TABLE d (amount DECIMAL)")

      # Two ordinary prices, stored as binary64 doubles.
      for text <- ~w('0.10' '0.20') do
        :ok = Sqlite3.execute(conn, "INSERT INTO d (amount) VALUES (#{text})")
      end

      # Measured, not assumed: the total is 0.30000000000000004.
      assert [[0.30000000000000004]] = query!(conn, "SELECT sum(amount) FROM d")

      # SQLite itself disagrees that the total is 0.30, so a month's spend can
      # never be compared or displayed exactly. Not every combination diverges
      # — 8.70 + 0.10 + 1.10 + 2.20 happens to land on 12.1 — which is worse
      # than consistent failure: the error is data-dependent and invisible.
      assert [[0]] = query!(conn, "SELECT sum(amount) = 0.30 FROM d")
    end
  end

  describe "INTEGER columns (amount_cents, per S8)" do
    test "round-trip exactly, including the cents", %{conn: conn} do
      :ok = Sqlite3.execute(conn, "CREATE TABLE p (amount_cents INTEGER)")

      cents = [12_345, 50_000, 870, 0, 1, 999_999_999]

      Enum.each(cents, fn c ->
        :ok = Sqlite3.execute(conn, "INSERT INTO p (amount_cents) VALUES (#{c})")
      end)

      rows = query!(conn, "SELECT amount_cents FROM p ORDER BY rowid")
      assert Enum.map(rows, fn [v] -> v end) == cents

      assert query!(conn, "SELECT DISTINCT typeof(amount_cents) FROM p") == [["integer"]]
    end

    test "keep NULL distinguishable from zero, which S4 depends on", %{conn: conn} do
      :ok = Sqlite3.execute(conn, "CREATE TABLE p (amount_cents INTEGER)")
      :ok = Sqlite3.execute(conn, "INSERT INTO p (amount_cents) VALUES (NULL)")
      :ok = Sqlite3.execute(conn, "INSERT INTO p (amount_cents) VALUES (0)")

      assert query!(conn, "SELECT amount_cents FROM p ORDER BY rowid") == [[nil], [0]]

      # "Price not entered yet" and "it was free" must never collapse into each
      # other: the missing-prices view is driven by this difference.
      assert query!(conn, "SELECT count(*) FROM p WHERE amount_cents IS NULL") == [[1]]
    end

    test "sum exactly, where the DECIMAL column could not", %{conn: conn} do
      :ok = Sqlite3.execute(conn, "CREATE TABLE p (amount_cents INTEGER)")
      :ok = Sqlite3.execute(conn, "INSERT INTO p (amount_cents) VALUES (10), (20)")

      # The same two prices that summed to 0.30000000000000004 as DECIMAL.
      assert query!(conn, "SELECT sum(amount_cents) FROM p") == [[30]]
      assert query!(conn, "SELECT sum(amount_cents) = 30 FROM p") == [[1]]
    end
  end
end
