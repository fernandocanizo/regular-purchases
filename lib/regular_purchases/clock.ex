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

  ## On device — verified 2026-12-16

  `:calendar.local_time/0` resolves through the OS timezone database, and on
  the phone it does follow the system setting. Measured over Erlang
  distribution against the app running on the device (Xiaomi 24069PC21G,
  Android 15, `persist.sys.timezone` = `America/Argentina/Buenos_Aires`):

      local_time     {{2026, 12, 16}, {9, 4, 43}}
      universal_time {{2026, 12, 16}, {12, 4, 43}}
      os:getenv("TZ")  false

  Three hours apart, which is the zone's offset, and `TZ` is unset — so the
  BEAM is reading the OS timezone database rather than an environment variable
  that a deploy might or might not set. That is what makes this function safe to
  build on.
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
