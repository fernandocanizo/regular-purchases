defmodule RegularPurchases.FakeClock do
  @moduledoc """
  A clock a test can move.

  `Mob.ScreenCase` runs screen callbacks in the test process, so the current
  date can live in the process dictionary: no process, no global state, and
  nothing to clean up between tests.

  Exists because a screen that reads `RegularPurchases.Clock.today/0` once at
  mount is wrong on device. Android keeps the BEAM alive in the background and
  nothing re-mounts the root screen, so an app opened on 31 December and used
  on 2 January would still be filing purchases under December.
  """

  @key :fake_clock_today

  @doc "Set what `today/0` will answer."
  @spec set(Date.t()) :: :ok
  def set(%Date{} = date) do
    Process.put(@key, date)
    :ok
  end

  @doc "Today, as last set."
  @spec today() :: Date.t()
  def today, do: Process.get(@key) || raise("FakeClock.set/1 was never called")
end
