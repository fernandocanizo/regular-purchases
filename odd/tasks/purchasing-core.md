# Purchasing core

Objective: the device-free heart of the app — the pure scheduling rule, the Ecto
schemas, and the context that queries them. Branch `feat/purchasing-core`,
delivery `ask-on-risk`, test runner `mix test`.

## Specs

The requirements live verbatim in `docs/superpowers/specs/2026-12-15-regular-purchases-design.md`,
committed on `main`. They are referenced by their own IDs rather than copied, so
there is one authority and no drift. The fragments below are the acceptance
criteria this feature is measured against.

**S1 — period in whole months.** Default 1, not required at input time. Longer
periods from a dropdown of month counts. User: *"the default is each month, but
some things I buy them every two months or whatever, so I need to have the
option to specify the period, even when the default is a month and I want it not
to be required to ease the input of new data"*

**S2 — periods are calendar-anchored.** A period is a calendar month bucket
(`2026-12`), not an offset from a timestamp. "What is still to buy" is a set
difference between the periods that should have been settled and the periods
that have been. No wall-clock arithmetic, no timezone handling in the due logic.

**S3 — re-anchoring is a per-item property.** `:consumable` re-anchors at
purchase — only ever one outstanding period, arrears can never accumulate.
`:fixed` does not re-anchor — each period is its own obligation, so unpaid
periods accumulate. User: *"if it's an utility bill, like gas for example, I may
pay it later, already due, but the company will keep billing me on the same
period basis, so for those kind of expenditures there's no need to re-anchor the
thing. However, if it's a consumable, like omega3, then yes, we need to
re-anchor it as it will be spend as I consume it."*

**S5 — arrears are one line per unpaid period.** December shows `Gas — November`
and `Gas — December` as two distinct settleable things, each with its own price.

**S8 — money is integer cents.** Column `amount_cents`, nullable, fixed scale of
100. Conversion only at the UI boundary. Never Ecto's `:decimal` (Risk R1).

**Scheduling rule (spec §4), the contract under test:**

- `:fixed` — every period on the track `anchor, anchor + p, anchor + 2p, …` that
  is `<= as_of_month` and has no purchase becomes its own line. Arrears
  accumulate.
- `:consumable` — `next_due = last_purchase_period + p`, or `anchor` if never
  bought. One line if `next_due <= as_of_month`. Never more than one.

Required test cases (spec §4, verbatim list):

- period boundary crossings (December → January, multi-year gaps)
- a fixed item never paid for many periods
- a consumable bought early, late, and exactly on time
- an item whose period changes after purchases exist
- an inactive item with history

**Out of scope here:** screens (S4 UI, S6 filter chips, S7 gestures), exports
(S9), charts. This feature is pure domain plus persistence.

**Decided 2026-12-16 (spec §4).** For a `:fixed` item, editing `period_months`
re-derives the track from `anchor_period`, not from the last purchase. The
user's words: *"editing :fixed items re-derives from anchor period"*. This is
what `Schedule.track/1` already did; it is now pinned by tests and documented.
See `odd/tasks/screens.md` L4 for the consequence.

## Tasks

- [x] T1 — R1 empirical proof: integer cents round-trip vs `:decimal` corruption on `exqlite`. S8. Route: inline. Status: done, commit `3b99c60`, 5 tests.
- [x] T2 — `Purchasing.Schedule.next_due/2` and `outstanding/3`, pure, exhaustive tests. S1,S2,S3,S5. Route: inline. Status: done, commit `3b99c60`, RED 0/26 observed then GREEN 26/26.
- [x] T3 — Ecto schemas + migrations: `categories`, `items`, `purchases`. S1,S3,S8. Route: inline. Status: done, commit `06286be`, RED (modules absent) then GREEN 53/53 suite.
- [x] T4 — `Purchasing` context: queries and settle commands. S3,S5. Route: inline. Status: done, commit `946e2b1`, RED 0/18 then GREEN 18/18.
- [x] T5 — `RegularPurchases.Clock`: every time by the phone, never UTC. Route: inline. Status: done, commit `3d52cef`, RED 0/3 then GREEN 3/3.
- [x] T6 — item and category CRUD. S1,S3,S6. Route: inline. Status: done, commit `bf56d35`, RED 0/27 then GREEN 101/101 suite.

## Log

**L1 — original request (2026-12-16), verbatim:** *"forget about that commit
message, I wrote one myself, all commmitted now, let's start developing the app.
Do you have everything necessary to work alone? I'm gonna hit the bed now and
will unplug the phone, can you advance some work without it?"*

**L2 — context.** Spike 1 (spec §9) is closed: the blank app runs on the phone
(`flc.ka.regular_purchases`, PID observed, `app.db` + `-wal` created on device by
the migrations, `mob_state.dets` persisting the theme). Spike 2 (swipe gestures,
S7) is untouched and needs the device, so it is not in this feature.

**L3 — route.** All four tasks are inline. No Writer trigger fires: the tasks are
sequential, each depends on the previous, and the user is asleep, so there is no
parallel launch. No Mapping trigger: the spec is the map.

**L4 — device-free scope.** Everything here runs under `mix test` on the host.
`exqlite` ships a bundled SQLite, so T1 and T3/T4 need no phone. On-device
verification of this feature waits for the phone to come back.

**L5 — T1 and T2 done (2026-12-16), commit `3b99c60`.** Suite 33 passed. RED was
observed first for T2 (0/26, module absent) and for nothing in T1, which
characterises SQLite rather than our code — stated in that test's moduledoc.

Two of my own test expectations were wrong and the code was right, both found by
running rather than by reading:

1. A float-error demo built on `Decimal.compare/2` proved nothing, because
   `Decimal.from_float/1` reconstructs the shortest round-tripping decimal and
   that comparison is numeric, so it ignores scale. Replaced with the measured
   divergence: `sum('0.10','0.20')` is `0.30000000000000004` and SQLite's own
   `= 0.30` returns false. Worth recording that `8.70 + 0.10 + 1.10 + 2.20` does
   land exactly on `12.1` — the corruption is data-dependent, which is worse
   than consistent failure.
2. "Only the most recent purchase sets the clock" asserted no outstanding line
   for a consumable last bought in November with a one-month period, as of
   December. December *is* due. The expectation was fixed to assert one
   December line across three list orderings, which is what actually proves
   order-independence.

**L6 — R1 is now closed.** The spec marked it "verified by reading source and
SQLite's datatype documentation, not by executing a test". It has now been
executed: DECIMAL takes NUMERIC affinity, `'500.00'` returns as integer `500`
with its scale gone, integer cents round-trip and sum exactly, and `NULL` stays
distinguishable from `0`. The spec's mitigation holds as written.

**L7 — assumption, not a requirement.** The spec names no ordering for
outstanding lines. `outstanding/3` sorts by period then item id so arrears read
oldest first and the pending screen does not reshuffle between renders. Flagged
as an assumption for the user to overrule.

**L8 — generated files left alone.** `mix format` wanted to reformat
`lib/regular_purchases/app.ex`, `home_screen.ex` and `mix.exs`; those changes
were reverted, since reformatting generated code creates noise against future
regeneration. The two remaining `mix credo --strict` findings are long lines in
the generated `home_screen.ex`, not in authored code.

**L9 — T3 and T4 done (2026-12-16), commits `06286be` and `946e2b1`.** Full suite
71 passed. `mix credo --strict` clean in authored files (it runs `ex_slop` as a
plugin, so that linter is covered too); the only two findings left are long
lines in the generated `home_screen.ex`, deliberately untouched.

**L10 — foreign keys on SQLite cannot become changeset errors.** Found by
running, not reading. The FK *is* enforced, but SQLite's "FOREIGN KEY constraint
failed" carries no constraint name, `ecto_sqlite3` reports it as `nil`, and
`assoc_constraint/2` therefore never matches — `Repo.insert` raises
`Ecto.ConstraintError`. The `assoc_constraint` calls were removed rather than
left as dead code implying otherwise, the limitation is documented in
`Purchase`'s moduledoc, and two tests now assert the raise. A caller that wants
a friendly message must check the row exists first. This is worth remembering
before building the item form.

**L11 — the clock is the caller's job, and this is a decision not in the spec.**
No function in `Purchasing` reads the clock; `as_of` / `purchased_on` are always
arguments. `Date.utc_today/0` is already the next day from about 21:00 in
Argentina, which would file a purchase under the wrong month on exactly the
evenings someone is most likely to be shopping. The spec says the due *logic*
needs no timezone handling, which is true and unaffected — but deciding "which
month is now" does, and that now sits with the screen. Flagged for the user.

**L12 — test scratch lives outside the worktree.** `test_helper.exs` points
`MOB_DATA_DIR` at a unique directory under the system temp dir and removes it at
exit, because `Repo.init/2` otherwise falls back to `$HOME` and a test run would
write `app.db` into the home directory. Migrations run on a normal pool before
the sandbox pool is installed, since `Ecto.Migrator` cannot open its transaction
through the sandbox.

**L13 — not done, and why.** No screens (S4 UI, S6 chips, S7 gestures), no
exports (S9), no item/category CRUD. Spike 2 (whether Mob exposes swipe actions
on list rows, S7) needs the device and the user's attention; S7 is the only
requirement at risk of not being deliverable. Nothing in this feature has run on
the phone yet: `mix mob.deploy --native` and an on-device check of the new
migration are the first things to do when the phone is back.

**L14 — user directive (2026-12-16), verbatim:** *"keep going with the items and
categories CRUD. Regarding 2, the app should write times according to phone, not
UTC"*

**L15 — T5, the clock (`3d52cef`).** The dates that carry meaning were already
local, since the context takes them as arguments; the only UTC values left in
the database were Ecto's `inserted_at`/`updated_at`, which defaulted to
`NaiveDateTime.utc_now/0`. Both schemas now autogenerate through
`RegularPurchases.Clock.local_now/0`. `Clock` is the single place the clock is
read: `today/0`, `local_now/0`, `current_period/0`.

**Unverified, needs the device:** `:calendar.local_time/0` resolves through the
OS timezone database, and Android is expected to set the process timezone from
the system setting, but that is not confirmed. Verified on the host only
(local `01:52` vs UTC `04:52`, offset `-0300`). Check it on the first deploy
that writes a row.

**L16 — T6, CRUD (`bf56d35`).** Categories and items both full CRUD. Two
decisions worth recording:

1. `delete_item/1` refuses with `{:error, :has_purchases}` once anything has
   been bought against the item. `purchases.item_id` cascades on delete, so
   without that guard deleting an item would silently destroy its purchase
   history. Retiring is the ordinary path; deletion is only for a mistyped
   entry never bought. The spec says "`active` rather than deletion" and says
   nothing about deleting a mistake, so this is an interpretation, flagged.
2. `delete_category/1` leaves items uncategorised rather than refusing, since
   the foreign key is `ON DELETE SET NULL` — dropping a filter chip should not
   take the things bought with it.

`outstanding/2` and `list_items/1` now share one private `items_query/1`
instead of two queries that could drift.

**Correction (2026-12-16).** The sentence above was written before the change
was checked: `active_items_query/1` was *not* removed, only orphaned, and
`mix compile` had been warning `function active_items_query/1 is unused` ever
since. Credo does not catch unused private functions; the compiler does. Deleted
in commit `0e1d05c`, and `mix compile --force --warnings-as-errors` is now part
of every check. `mix test --warnings-as-errors` too, since `mix compile` does
not compile test files and one warning had been sitting in `schedule_test.exs`
since T2.

**L17 — still not done.** Screens (S4 UI, S6 chips, S7 gestures), exports (S9),
and Spike 2. Nothing in this feature has run on the phone.

**L18 — this feature is closed; the screens continue in `odd/tasks/screens.md`.**
All of S4's UI, S6's chips and S7's gestures are built there, along with a
Places screen that §5 omitted. Two things from this document were settled after
it was written: the `:fixed` re-derivation decision (above), and the clock,
which was **verified on the device** — `:calendar.local_time/0` on the phone
returns 09:04:43 against 12:04:43 universal, with `TZ` unset, so the BEAM reads
the OS timezone database. See `screens.md` L17 for the measurement.
