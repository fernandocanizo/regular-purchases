# Screens

Objective: the four screens of spec §5 — Pending (home), Items, History,
Missing prices — on top of the finished purchasing core. Branch
`feat/purchasing-core`, delivery `ask-on-risk`, test runner `mix test`.

## Specs

The requirements live verbatim in
`docs/superpowers/specs/2026-12-15-regular-purchases-design.md`, committed on
`main`. Referenced by ID rather than copied, so there is one authority.

**S1 — period in whole months, from a menu.** User: *"Also a deployable menu
with number representing months: 1, 2, 3, etc."* and *"I want it not to be
required to ease the input of new data"*.

**S4 — ticking is the purchase; the price is optional.** User: *"I may be in the
supermarket, for example, buying several things, and I may not want to be
bothered to enter the price right away. So let's make it optional: I may or may
not enter the price when I tick it."*, *"I must have the option to later look at
bought things and edit the price"*, *"I will eventually fill the price data"*.
Consequence from the spec: missing prices must be **visible**, not merely
editable — a dedicated view plus a count badge on the home screen.

**S5 — arrears are one line per unpaid period.** December shows `Gas — November`
and `Gas — December` as two distinct settleable things, each with its own price.

**S6 — filter by category, the place of purchase.** User: *"in general the
filters are associated to the place where I buy the stuff, so if I'm going to
the farmacy, I'd like to only see the things that can be bought in a farmacy"*.

**S7 — swipe-right also marks an item bought.** User: *"besides the checkbox to
tick, make slide-right to also mark an item bought for that month"*.

**S8 — money is integer cents.** Conversion happens **only** at the UI boundary.

**Screens (spec §5):**

| Screen | Purpose |
|---|---|
| Pending (home) | Outstanding lines for the current month. Category filter chips. Checkbox or swipe-right to settle, with an optional price field. Badge showing the count of purchases missing a price. |
| Items | Add and edit: name, category, period dropdown, consumable/fixed toggle, active flag. |
| History | Purchases by month, with inline price editing. |
| Missing prices | Purchases where `amount_cents IS NULL`. The working surface for S4. |

**Out of scope here:** exports (S9), charts.

## What the Mob docs constrain

Read from `deps/mob/` at the version in `mix.lock`, not from memory.

- **No checkbox and no picker.** `deps/mob/priv/tags/android.txt` lists the
  Android tags: there is no `Checkbox` and no `Dropdown`. `guides/events.md`
  states it outright: *"Mob does not currently expose a core picker, menu, or
  segmented-control primitive."* So S1's "deployable menu" is an
  `Mob.Alert.action_sheet/2`, and the tick is a `<Toggle>`.
- **Swipe exists, so S7 is deliverable.** `guides/event_audit.md` documents
  `on_swipe_right={{pid, tag}}` delivering `{:swipe_right, tag}`, with Compose
  gesture handling wired per node. The same file marks physical-device
  verification pending for gesture/scroll conflicts — Spike 2's remaining
  question is only that conflict, not whether the API exists.
- **A tab bar draws no chrome.** `guides/navigation.md`: the runtime backs
  `tab_bar/1` but *"declaring it does not yet draw a bottom tab bar"*. So: one
  stack, with push buttons.
- **Popping back does not re-mount.** `guides/navigation.md` says screens
  *"stay alive with their state"*, and `Mob.Screen` has no appear/resume
  callback (grepped). A child screen that changes data therefore has to tell
  its parent; the parent's pid is passed down in params.

## Tasks

- [x] T7 — close the `:fixed` re-derivation decision; delete dead `active_items_query/1`. Route: inline. Status: done, commit `0e1d05c`, 4 characterisation tests, suite 105.
- [x] T8 — `RegularPurchasesUi.Money`: parse and format cents. S8. Route: inline. Status: done, RED 0/16 then GREEN 16/16, suite 121.
- [ ] T9 — Pending screen, the new root. S4,S5,S6,S7. Route: inline.
- [ ] T10 — Items screen, with the period action sheet and category management. S1,S3,S6. Route: inline.
- [ ] T11 — History screen, purchases by period with inline price editing. S4. Route: inline.
- [ ] T12 — Missing prices screen. S4. Route: inline.

## Log

**L1 — original request (2026-12-16), verbatim:** *"keep going with the screens,
editing :fixed items re-derives from anchor period"*

**L2 — route.** All inline. No Writer trigger fires: the screens are sequential
(each later screen is reached from the Pending screen, and all four share the
money helper), so there is no set of independent units to launch in one turn.
No Mapping trigger either — the `deps/mob/guides` are the map and were read
directly.

**L3 — my own earlier report was wrong, and the compiler had been saying so.**
`active_items_query/1` was reported as folded into `items_query/1` in
`purchasing-core.md` L16. It was not: the duplicate was left behind as dead
code and `mix compile` had been warning `function active_items_query/1 is
unused` ever since. Credo does not catch unused private functions; the
compiler does. Removed, and `mix compile --force --warnings-as-errors` is now
part of every check.

**L4 — T7, the re-derivation decision.** The user's answer matches what
`Schedule.track/1` already did, so this is a characterisation test rather than
a change: no RED step, stated in the test's moduledoc. The behaviour is now a
decision instead of an accident, and a refactor that starts the track from the
last purchase has to break a test to do it.

The consequence worth repeating to the user: a quarterly bill anchored in
January, paid in January and April, switched to monthly in June **immediately
owes February, March, May and June**. Those months were never on the quarterly
track, so nothing settles them. Documented in `Schedule`'s moduledoc, in
`Item`'s, and in spec §4.

**L5 — T8, money at the UI boundary.** RED 0/16 observed, then GREEN 16/16,
suite 121. One rule covers every input: a final separator followed by one or
two digits is the decimal point, followed by exactly three it is a thousands
separator. Both `.` and `,` work in either role, because an Android decimal
keyboard offers whichever the locale prefers and a receipt is printed however
it is printed. No float is produced at any point — parsing works on the digit
strings either side of the separator, which is the whole reason this module
exists rather than a `String.to_float/1` call.

Refused rather than guessed: more than two decimals, a negative, a trailing
separator. Also refused: a space *between* digits. Only the edges are trimmed,
because turning `1 2` into `12` would save a wrong price silently, and that is
the one failure mode a price field must not have.

`format/1` uses the Argentine convention (`1.234.567,89`) because that is where
the phone is. **Assumption, flagged:** the spec names no display format. It is
two module attributes to change, and `parse/1` accepts both conventions either
way, so flipping it cannot break the round trip — which is itself a test.

**Two of my own mistakes, both caught by a machine rather than by reading:**

1. `mix compile --warnings-as-errors` rejected the first version: Elixir's type
   checker proved `digits_only/1` can never return `:error`, because the regex
   in `parse_stripped/1` has already established the string is digits and
   separators. Two `:error` branches were unreachable defensive code. Removed.
2. The first `group_digits/1` reversed the graphemes, chunked, joined, reversed
   the string, then had to un-reverse each group again with a second pass.
   Reversing the *string* first and chunking that needs no fix-up.
