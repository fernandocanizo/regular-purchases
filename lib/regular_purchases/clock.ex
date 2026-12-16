defmodule RegularPurchases.Clock do
  @moduledoc """
  The phone's clock.

  Every time and date this app records follows the device's local wall clock,
  never UTC. For a purchase tracker that is the only reading that makes sense:
  a bottle bought at nine in the evening on the 31st belongs to that month, and
  `Date.utc_today/0` would file it under the next one — from about 21:00 in
  Argentina, UTC is already tomorrow.

  Screens call `today/0` and pass the result down; nothing deeper in the
  application reads the clock, so the scheduling rule and the context stay
  testable with fixed dates.

  ## On device

  `:calendar.local_time/0` resolves through the OS timezone database. Android
  sets the process timezone from the system setting, so this follows the
  phone — **unverified on device**, and worth confirming on the first deploy
  that writes a row.
  """

  @doc "Today, by the device's local clock."
  @spec today() :: Date.t()
  def today, do: NaiveDateTime.to_date(local_now())

  @doc "The current local wall-clock time, to the second."
  @spec local_now() :: NaiveDateTime.t()
  def local_now, do: NaiveDateTime.local_now()

  @doc "The current month as a period: today, pinned to the first."
  @spec current_period() :: Date.t()
  def current_period, do: today() |> Date.beginning_of_month()
end
