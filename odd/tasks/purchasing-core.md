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

**Open, not decided (spec §4).** For a `:fixed` item with `period_months > 1`,
whether editing `period_months` on an item with existing purchases re-derives
the track from `anchor_period` or from the last purchase. It affects one
function and no schema. `outstanding/3` does not depend on it, so this feature
proceeds without it; the editing path waits for the user's answer.

## Tasks

- [ ] T1 — R1 empirical proof: integer cents round-trip vs `:decimal` corruption on `exqlite`. S8. Route: inline. Status: pending.
- [ ] T2 — `Purchasing.Schedule.next_due/2` and `outstanding/3`, pure, exhaustive tests. S1,S2,S3,S5. Route: inline. Status: pending.
- [ ] T3 — Ecto schemas + migrations: `categories`, `items`, `purchases`. S1,S3,S8. Route: inline. Status: pending.
- [ ] T4 — `Purchasing` context: queries and settle commands. S3,S5. Route: inline. Status: pending.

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
