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
- [x] T9 — Pending screen, the new root. S4,S5,S6,S7. Route: inline. Status: done, RED 0/20 then GREEN 20/20, suite 139.
- [x] T10 — Places screen: the categories S6 filters by. S6. Route: inline. Status: done, RED 0/16 then GREEN 16/16, suite 157.
- [x] T11 — Items screen and the item form, with the period and kind pickers. S1,S3,S6. Route: inline. Status: done, RED 0/37 then GREEN, suite 197.
- [x] T12 — History screen, purchases by period with inline price editing. S4. Route: inline. Status: done, RED 0/12 context then 0/19 screen, GREEN both.
- [x] T13 — Missing prices screen. S4. Route: inline. Status: done, RED 0/11 then GREEN 11/11, suite 241.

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

**L6 — T9, the Pending screen.** RED 0/20 then GREEN 20/20, suite 139.
`mix credo --strict` now reports **no issues at all**, because the generated
`home_screen.ex` that held the only two remaining findings is gone.

**S7 is deliverable, and Spike 2's question is narrower than the spec thought.**
`guides/event_audit.md` documents `on_swipe_right={{pid, tag}}` delivering
`{:swipe_right, tag}`, and `renderer.ex:677` wires it, with the per-node Compose
gesture handling in `MobBridge.kt`. The spec's "Mob's support for swipe actions
on list rows has not been confirmed" is answered: the API exists. What is still
open is only the conflict between a right-swipe and the enclosing `<Scroll>`,
which `event_audit.md` itself marks as pending physical-device verification.

**Every event tag carries the period.** S5 means one item can own several lines
at once, so `{:settle, item_id}` would be ambiguous between `Gas — November` and
`Gas — December`. The events guide also warns that an index tag settles whatever
slid into that position when the list changes under the finger. Tags are
therefore `{:settle, item_id, "2026-11-01"}`. Handler tags never cross to native
— `renderer.ex:566` registers them and only a handle id is sent — so any Elixir
term works, at the cost of losing the `accessibility_id` that atom tags get.

**Decisions not in the spec, flagged:**

1. **Untoggling does nothing.** A toggle returning to false is not an undo: the
   purchase is already a row. Correcting a mistake belongs on History, as a
   deliberate act rather than a stray finger.
2. **The demo theme picker is gone** with `HomeScreen`. The saved choice is not:
   `App.on_start/0` now restores it from `Mob.State` before the first frame, so
   it survives whichever screen is root. Say the word and the control comes back
   as a settings row.
3. **UI copy is English**, per the artifact-language rule, including month names
   from `Calendar.strftime/2`.
4. **Nav buttons to the other three screens are not here**, because their
   modules do not exist yet. Each later task adds its own, so every commit
   leaves a working app.

**L7 — two more of my own test expectations were wrong, the code right.**

1. I asserted `"12,345"` was an unreadable price. Under the separator rule I had
   just documented, a final separator with exactly three digits is a thousands
   separator, so it is twelve thousand three hundred and forty-five — correctly
   parsed to `1_234_500`. Changed to `"12,3456"`, which has four decimals and is
   genuinely refused.
2. I asserted a chip label appeared in `text(view)`. `Mob.ScreenCase.text/1`
   collects `:text` nodes only (`screen_case.ex:457`), so a `<Button>`'s label is
   never in it. The test now reads the labels off the tree with
   `find_all(:button)`, which is a stronger assertion anyway: it pins the order
   as well as the contents.

**L8 — a prop the docs disagreed with.** `padding={{0, 0, 4, 0}}` was wrong:
`guides/styling.md` maps `padding` to `Modifier.padding(all =)`, a single
number or token, and per-edge padding is `padding_top/right/bottom/left`.
`assert_renderable/1` did not catch it, because it checks node *types*, not
props. `width` on a `<TextField>` was checked the other way and is fine —
`MobBridge.kt:7770` reads it in the shared modifier builder, so it applies to
any node, not just images.

**L9 — T10, the Places screen.** RED 0/16 then GREEN 16/16, suite 157, Credo
clean, no compiler warnings.

**A gap in spec §5, not a new requirement.** §5 lists four screens and none of
them creates a category. Without one the Pending screen's filter chips are
permanently empty and the item form's category field has nothing to offer, so
S6 is undeliverable as written. Added as a small fifth screen — list, name
field, rename, delete — reached from a button on Pending. Flagged as an
interpretation.

**The stale-screen problem, solved rather than ignored.**
`guides/navigation.md` says a screen that is popped back to "stays alive with
their state", and `Mob.Screen` has no appear or resume callback (grepped the
source, not guessed). A screen that changes data therefore has to tell the one
below: the pusher passes its pid as `notify`, the child sends
`:purchasing_changed` after every write, and Pending reloads on it. A test
drives exactly that: it settles a line behind the screen's back, asserts the
list is *still stale*, then asserts the message fixes it.

**An alert answer is a bare atom** (`Mob.Alert`'s button table), so it cannot
carry which place is being deleted. The id is kept on the socket as
`pending_delete` and cleared on both answer and dismissal.

**L10 — a third wrong assertion of my own.** `button_labels/1` matched every
button on the screen, so adding the Places nav button broke the chip test. The
assertion now reads the chips out of the one `:wrap` node, which is what it
meant all along — the test was coupled to the whole screen when it only cared
about the chips.

**L11 — T11, Items and the item form.** RED 0/37 then GREEN, suite 197, Credo
clean, no compiler warnings.

**Two different pickers, and the reason is the atom table.** S1's "deployable
menu with number representing months" and the place field both need a menu that
Mob does not have. They ended up on different primitives:

* **Period** is an `Mob.Alert.action_sheet/2`. Twelve options fixed at compile
  time, so `:period_1` … `:period_12` are compile-time atoms too.
* **Place** is a `<Sheet>` of buttons. An action sheet answers with a bare atom
  (`Mob.Alert`'s button table), and the number of places is unbounded, so one
  row per place would mean minting an atom per database row. A sheet row's tag
  is an ordinary term, so `{:pick_place, id}` costs nothing. This was a design
  change made during implementation: the tests were written for an action sheet
  first, and rewritten once the atom cost became clear.

**The start month is a field spec §5 never mentions.** `anchor_period` is
required by the schema, and no screen in §5 sets it, so it would have stayed at
whatever the form defaulted to. It defaults to the current month and is shown
**only for a `:fixed` item**, because that is the only kind where it is
load-bearing — it decides which months a bimonthly bill falls on, and since the
decision in L4 editing the period re-derives the whole track from it. The
field's help text says exactly that, so the surprise in L4 is visible at the
moment it can be caused. For a `:consumable` the first purchase makes the
anchor irrelevant, and a field that stops mattering is a field that misleads.

**`delete_item/1`'s refusal becomes a sentence.** The context returns
`{:error, :has_purchases}`; the screen turns it into "Omega3 has purchases, so
deleting it would take them too. Retire it instead." — naming the alternative
rather than just refusing.

**L12 — two more wrong assertions of mine, same two lessons.**

1. I guessed `navigated_to/1` returns `nil` or `:popped` after a pop. It returns
   `{:pop}` — `Mob.Socket.pop_screen/1` puts that in `nav_action`
   (`socket.ex:217`) and `navigated_to/1` passes unknown shapes through
   unchanged (`screen_case.ex`).
2. I asserted the chosen period appeared in `text(view)` — the third time I have
   made this mistake. `text/1` reads `:text` nodes only; a `<Button>` label is
   never in it.

**L13 — `mix format` rewrites the `~MOB` sigil's layout.** A multi-line
`<Button>` with five props gets collapsed onto one line if it fits in 98
columns, so a scripted edit that matches the pre-format text fails after the
file has been formatted once. Match the formatted text, or format last.

**L14 — T12, History, and the three context functions it needed.** RED 0/12 for
`history/1`, `delete_purchase/1` and `period_total/1`, then 0/19 for the screen;
GREEN both, suite 241, Credo clean, no compiler warnings.

**Grouped by period, not by the day it was paid.** S5 attributes spend to the
period it covers, so November's gas bill paid on 5 December appears under
**November**, with "5 December" on the row as the day it happened. Grouping by
`purchased_on` would quietly move arrears into the month they were cleared and
make every late payment look like a spike. Pinned by a test that settles
November in December and asserts the group is November.

**`period_total/1` returns 0, not `nil`.** `Repo.aggregate(:sum, :amount_cents)`
returns `nil` when every row in the period is `NULL`, which reads as "no data"
where the honest answer is "nothing counted yet". Unpriced purchases contribute
nothing rather than making the whole month unknown.

**Paging, and why it is not optional.** `<LazyList>` builds only the visible
rows, but Mob has no LiveView-style `stream`: the list lives in assigns, so its
length is the app's memory. Rows arrive a page at a time. On Android
`on_end_reached` fires every time the last row comes back into view
(`guides/components.md`: "On Android there is no latch"), so the handler is
idempotent and stops when the database runs out — there is a test for firing it
twice past the end. Also: `history/1` orders by `period DESC, id DESC`, because
`period DESC` alone leaves ties for SQLite to break however it likes, which can
repeat or skip a row between pages.

**A price commits on keyboard return, not on every keystroke.** Writing on
change would store `1` on the way to `12,50`.

**L15 — T13, Missing prices.** RED 0/11 then GREEN 11/11.

**An empty submission is not an error.** Leaving the field blank is the state
the purchase is already in, so there is nothing to object to — the user looked
and moved on. **Zero is a price**, and a different thing: `Money.parse/1` reads
`0` as 0 cents and only an empty field as `nil`, which is what keeps "free"
apart from "not filled in yet" and is why `amount_cents` is nullable rather than
defaulting to zero.

**The badge is now the way in.** `Mob.Alert` was not involved; the Pending
screen's "N prices missing" became a pill button that pushes this screen, so S4's
"make missing prices visible, not merely editable" has a route rather than a
label. All four navigation targets now exist, so Pending carries Items, History
and Places, and the three near-identical `push_screen` calls were folded onto
one `push/2` that always hands down both `notify` and `today`.

**L16 — the fourth and fifth time I asserted a Button label was in `text/1`.**
Once for the chips, once for the chosen period, and again here when the badge
stopped being a `<Text>`. `Mob.ScreenCase.text/1` gathers `:text` nodes only
(`screen_case.ex:457`). Worth writing down as a rule rather than relearning:
**any assertion about a label the user taps has to read the tree.** The helper
also had to cope with `find(view, :wrap)` returning `nil` when there are no
categories, since `find_all/2` raises on `nil`.

## Still not done

* **Exports (S9)** — CSV and `VACUUM INTO` + `PRAGMA integrity_check`. Not
  started; out of scope for this feature document.
* **On device: no screen here has run on the phone.** Every screen is tested in
  the BEAM only. Two things cannot be settled on a laptop: the right-swipe
  versus the enclosing `<Scroll>` (`guides/event_audit.md` marks gesture/scroll
  conflict as pending physical-device verification), and whether the Android
  decimal keyboard offers the comma these parsers accept.

**L17 — the clock question is settled, on the device.** The phone came back
mid-task, so the one item flagged "unverified on device" in `Clock`'s moduledoc
was measured rather than left open. `mix mob.connect` could not attach to an app
launched with `am start`: the connector restarts the app to give it a
serial-suffixed node name (`connector.ex:323`), and an app started by hand never
registers that name in EPMD. Restarting it through `MobDev.Connector.connect_all/1`
attached, and an `:rpc` to the device returned:

    local_time       {{2026, 12, 16}, {9, 4, 43}}
    universal_time   {{2026, 12, 16}, {12, 4, 43}}
    os:getenv("TZ")  false

Three hours apart, which is `America/Argentina/Buenos_Aires`, and `TZ` unset —
so the BEAM reads the OS timezone database rather than an environment variable a
deploy may or may not set. `Clock.local_now/0` wraps exactly this call, so it
follows the phone. Recorded in the moduledoc as verified, with the measurement.

What this does **not** prove: the screens themselves, since the APK on the phone
is the old build. The probe measured OTP and Android behaviour, not this
branch's code.

**L18 — a review pass found three real defects in work already committed.**
All three would have shipped. Each was reproduced before being believed, and
each is now pinned by a test.

1. **`Money.parse/1` never checked the whole-number part.** `"1.2.3"` parsed to
   `12,30`, `"12.50.3"` to `1.250,30`, `"1.23,45"` to `123,45` and `"1.234,567"`
   to `1.234.567,00`. Every one of those is a typo accepted as a price, which is
   precisely the failure the module's own docs called unacceptable. The rule now
   has a second half: if a separator is acting as a thousands separator, the
   whole part must be grouped properly — 1–3 digits, then groups of exactly
   three, all with the same character — and a final separator that *differs*
   from the grouping character is the decimal point, so three digits after it is
   one too many.

2. **`today` was frozen at mount on a screen that never re-mounts.** Verified
   earlier in L9 that popping back does not re-mount, and Android keeps the BEAM
   alive in the background — so an app opened on 31 December and used on 2
   January would record `purchased_on` as 31 December, settle a consumable into
   December, and never show January's lines. The exact bug `Clock` was written
   to prevent, one scale worse. The mount param is now a *clock source*,
   resolved on every `load/1`; a `Date` may be passed instead of a module to
   freeze it, which is what most tests do. `Mob.Device.subscribe([:app])`
   delivers `{:mob_device, :did_become_active}` from Android's
   `MainActivity.onResume`, so returning to the foreground reloads. Tested with
   a fake clock in the process dictionary, moved across a year boundary.

3. **`ItemsScreen` swallowed `:purchasing_changed`.** The form reported up to
   Items, and Items only reloaded itself. Pending → Items → Add → Save → Back
   therefore showed a Pending list without the new item. It now forwards.

**Also fixed in the same pass:** `HistoryScreen` computed period totals inside
`render/1`, so every keystroke in a price field fired one query per period on
screen — `usage-rules.md` says to keep `render/1` pure, and it is called after
every callback. Totals move to assigns. Filter chips were tagged by category
*name*, which two places could share; now by id. And a filter whose place is
deleted elsewhere now falls back to showing everything, instead of an empty list
with no chip highlighted.

**L19 — what the checks do and do not cover.** `mix compile --warnings-as-errors`
does **not** compile test files: a warning had been sitting in
`schedule_test.exs` since T2. `mix test --warnings-as-errors` is now part of the
check set too. Final state: **250 tests passing**, `mix credo --strict` with no
issues, no compiler warnings in either environment, authored files formatted.

**L20 — native review assessment, recorded not skipped.**
`gentle-ai review mode status` → on (decided by global).
`gentle-ai review assess --base-ref 4f47dc2 --committed-only --json` over the
whole branch → `risk: medium`, one reason (`executable_change` on
`lib/regular_purchases/app.ex`), 30 paths / 4507 lines, **`review_due: false`,
`review_due_reason: under_budget`**. Medium / under-budget is not auto-reviewed:
it stays pending until a high-risk commit or until the user asks, so no review
was started.

No commit on this branch names a high-risk item, so none was escalated: no
migration or change to stored data, no auth or secrets, no public API or config
format others consume, no concurrency, nothing in the installer/release/CI path
(`app.ex` changed which screen is root, which is app behaviour rather than
delivery tooling), and every change is covered by tests. `Risk: none` for the
branch.

**L21 — the screens ran on the phone for the first time, and the device found a
bug the whole host test suite could not.**

Deployed to `2da19347` with `mix mob.deploy --native --device 2da19347`. The
first attempt failed before Gradle even started: *"zig version mismatch: found
0.17.1, but Mob requires 0.17.0"*. The pin lives in `.envrc` (`PATH_add
~/.local/opt/zig-x86_64-linux-0.17.0`) and a non-interactive shell does not run
the direnv hook, so every build command on this project has to be
`direnv exec . mix …`. Mob's own error text recommends `mise`, which this
machine does not use; the PATH pin is the standing answer.

The build then succeeded, the APK was `UP-TO-DATE` (nothing native changed —
the screens travel in the 361 BEAM files that are pushed separately), the
migration `20261216000000 CreatePurchasingTables` ran on the device, and the
three queries of `PendingScreen.load/1` appeared in `logcat`: categories, active
items, and the count of purchases with a NULL `amount_cents`. No exception.

**The bug.** A screenshot showed the nav row reading `Items`, `His…`, `Pla…`.
The cause is in `deps/mob/guides/styling.md:299`: the `:button` component
default is `padding: :space_md`, and `space_md` is 16. That padding is applied
to the Button's *outer* modifier, on top of Material 3's own
`ButtonDefaults.ContentPadding` of 24dp a side, which `MobButton` never
overrides (`MobBridge.kt:5517`). The same function hardcodes `maxLines = 1,
overflow = TextOverflow.Ellipsis` (`MobBridge.kt:5526`), so the label is cut
rather than wrapped.

The arithmetic on this phone (1220px at density 480, so 407dp wide): 375dp of
content after the column padding, less 16dp for two spacers, is 119dp a button.
Take 32dp of Mob padding and 48dp of Material padding and 39dp is left for the
label. `Items` fits in it; `History` and `Places` do not. Fixed by overriding
`padding={:space_xs}` on the three nav buttons, which returns 24dp. Verified on
the device: all three labels now render in full.

Every other multi-button row was checked and is safe: each already overrides to
`:space_sm`, and the only other weighted pair (Save/Cancel on the item form)
gets about 103dp for a 43dp label.

**Why no test caught it, and what that means.** `assert_renderable/1` checks
node *types*, not props (already recorded in L12), and `Mob.ScreenCase.text/1`
gathers `:text` nodes only, so a Button label is invisible to it (L13). Nothing
in a host test measures a glyph. This class of defect — a label that fits the
tree but not the screen — is only ever found by looking at the device. The 250
passing tests were all still green while the app read `His…`.

**L22 — the hot-load loop is the fast way to work on screens.**
`mix mob.deploy --device <id>` without `--native` pushes only BEAM files and
reports `✓ (dist, no restart)`: the running app picks up the new code without
restarting, and the screen re-renders. Roughly fifteen seconds against two
minutes for a native build. Use `--native` only when Kotlin or the NIF changes.

**L23 — the user answered the three device questions (2026-12-16), verbatim:**
*"1. don't know, the gesture works, but there's no animation to actually see
what's going on. Let's add an animation, so one can cancel de gesture mid-way
if it pleases"*, *"2. yes"*, *"3. yes"*.

So the decimal keyboard does offer the comma the parser accepts, and it does
have a Done key: History and Missing prices commit on submit, and nothing is
lost on Back. Both of those unknowns close with no code change.

**Spike 2 is now fully closed.** The gesture works inside the enclosing
`<Scroll>`, and the bridge says why by design: a node that declares only
horizontal swipe handlers gets `detectHorizontalDragGestures`
(`MobBridge.kt:4723`), which claims the gesture only once the drag crosses slop
**horizontally**, so a vertical drag is never claimed and reaches the parent
scroll. The guide's "not confirmed" is settled in the affirmative.

**L24 — the swipe now follows the finger and can be called off.**

The complaint was exact: the gesture works but nothing is drawn on the way, so
a tick cannot be aimed or cancelled. Two framework facts shaped the answer, both
read rather than recalled:

1. **Mob has no animation API.** `coming_from_liveview.md:30`: *"There is no
   general animation API beyond navigation transitions."* There is no tween to
   run, so the finger-tracking *is* the animation, and the snap back on release
   is instant. A `send_after` tween engine was considered and rejected: it would
   be a private animation runtime living in a screen.
2. **`on_drag` is canvas-only** (`MobBridge.kt:6557`), so the continuous signal
   had to come from `on_touch`, which observes at Compose's Initial pass and
   **never consumes** (`MobBridge.kt:4774`). That is what lets it report the
   finger without taking the gesture away from the swipe detector or the scroll.

**The shape, and the trap it avoids.** `on_touch` reports `x` as dp **from the
node's own top-left**. Putting `offset_x` on the same node that reports the
touch measures the finger in a frame that the offset keeps moving: the reported
`x` stops changing as the node chases the finger, and the offset converges on a
fixed point instead of tracking. Worse, `detectHorizontalDragGestures`
accumulates its `dx` in that same local space, so a node that chases the finger
can drive the swipe's own `dx` toward zero. The fix is structural, not
arithmetic: the `<Box>` stays still and carries both gestures, and only the
content `<Row>` inside it takes `offset_x`. Then `offset = x - x0` with nothing
to integrate and nothing to lag.

**Why the settle moved into Elixir.** The bridge's swipe threshold is
`minDistance = 30.dp`, hardcoded at `MobBridge.kt:4695` and measured after touch
slop, so it fires at roughly 38dp of travel — reached almost as soon as the row
moves. Any visible threshold worth cancelling against is further out than that,
and two different numbers would mean the cue promises something the detector
refuses. So `drag_end/3` decides at `:up` against `@drag_commit_dp` (96dp), and
the cue reads the same attribute. `on_swipe_right` remains, pointing at a
handler that does nothing **on purpose**: declaring it is what installs the
horizontal detector that wins the gesture from the `<Scroll>`. It looks like
dead code and is not; the comment above `@drag_slop_dp` says so.

**This is a behaviour change worth stating:** the distance needed to tick a line
goes from about 38dp to 96dp, and a drag that returns short of it now settles
nothing. Previously the classifier's net-`dx` rule gave cancellation by
accident; now it is the point.

**Mirroring the detector in Elixir.** `on_touch` does not consume, so it also
sees the start of every vertical scroll. `axis/3` decides once, at 8dp of slop,
on the dominant axis, and then holds that decision for the rest of the gesture —
without it a scroll would nudge rows sideways on the way past. Leftward travel
clamps to zero (only a right-swipe settles) and rightward clamps at 160dp.

**Cost.** Each move re-renders the whole Pending tree, so the handler assigns
the offset and nothing else: no `load/1`, no query. `delta: 2` halves the
traffic against the 1dp default. The detectors survive this because the bridge
keys the swipe on its axis booleans and the touch observer on a constant, never
on the handles, which change every render (`MobBridge.kt:4669`, `:4774`).

**13 new tests** drive `{:touch, …}` through `handle_info/2` and assert
`offset_x` in the tree — `text/1` cannot see a prop. They cover slop, the axis
lock, the left clamp, the max, commit, cancel-by-sliding-back, release-short,
`:cancel`, the cue's two states, one row moving while its sibling does not, and
a typed price surviving the drag. **263 passing**, Credo clean, no warnings.

**Not verified on the device, and why.** The code is hot-loaded onto the phone,
but by the time it was the user had put **real data** into the app — four places
and five purchases awaiting prices — and nothing was outstanding, so there was
no row to drag. Creating or deleting records to make one would be writing to
their data, so it was not done. What remains unproven on hardware is only the
feel: that `:up` arrives rather than a synthesised `:cancel` once the detector
has consumed the drag (the bridge's own comment at `MobBridge.kt:4765` says a
real lift is never consumed upstream of the Initial pass, which is evidence but
not a measurement), and that the 60 Hz of re-renders keeps up.

**L25 — the drag works on the device, and gains colour (2026-12-16).**
The user confirmed the finger-tracking swipe: *"works find and provides good
feedback"*. That settles the two things L24 left unproven on hardware: `:up`
does arrive rather than a synthesised `:cancel` once the detector has consumed
the drag, and the 60 Hz of re-renders keeps up.

Their next request, verbatim: *"however I think we can do better: let's also
turn a highlight, let's change the background color also while it's being
moved, so it's better noticed"*.

Three things now turn on the single `@drag_commit_dp` boundary, so the whole
row speaks with one voice and none of it can promise a tick the threshold would
refuse:

| | at rest | sliding | past 96dp |
|---|---|---|---|
| strip (the `<Box>`) | `:background` | `:surface` | `:primary` |
| the row that moves | `:background` | `:surface_raised` | `:surface_raised` |
| the cue | "Keep sliding", `:muted` | same | "Release to tick", `:on_primary` |

**The strip lives on the stationary `<Box>`, not on a reveal layer of its
own.** This is the same structural argument as L24. A separate reveal node
would have to match the content row's height to look like anything but a
stripe, and it cannot know that height — the row is as tall as its tallest
child, which depends on the item's name wrapping and on whether the
price-error line is showing. The Box is *already* exactly that size, because
it is the thing the row is measured inside. Colouring it costs one prop and
cannot get the geometry wrong.

**The moving row must stay opaque whatever colour it takes**, or the strip and
the cue show through the thing sliding over them. Both of its values are, and
`row_color/1` exists so that stays deliberate rather than incidental.

At rest the strip is the page colour, so a row nobody is touching looks exactly
as it did before. `strip_color(+0.0)` and `row_color(+0.0)` match positive zero
explicitly, which is what Elixir 1.20 wants in a float pattern; every path into
them returns a float (`clamp/1` returns `0.0` or a `* 1.0` product, and
`row_offset/2`'s fallback is `0.0`), so neither can fall through to the sliding
clause and tint a row that is standing still. A test pins that.

**6 more tests**, covering rest, sliding, armed, sliding back below the
threshold, release, and one row highlighted while its sibling is not. **269
passing**, Credo clean, no warnings, hot-loaded onto the phone.

**L26 — the place filter becomes one thing, shared by two screens (2026-12-16).**
User request, verbatim: *"present same place filters on the items view, add an
\"Sin clasificar\" class that shows all the ones that don't have a place
defined. Main view and items view should share same filters"*.

**One question was asked, because the readings differed in work:** whether
"share same filters" meant the same *chips* or the same *selection*. Answer:
**share the selection** — pick a place on Pending, open Items, and it is
already filtered; change it there and Pending adopts it.

**`nil` and `:none` are different questions.** `category_id: nil` already meant
"do not filter", so "which things did I never give a place to?" could not reuse
it. `Purchasing.items_query/1` gains a `:none` clause that becomes
`is_nil(i.category_id)`. Because `outstanding/2` and `list_items/1` have shared
that one private query since T6, both screens got the new case from a single
three-line change.

**`RegularPurchasesUi.PlaceFilter` is new, and is the point of the task.** The
request was for the two screens to agree, and two copies of a chip row agree
only until someone edits one. The module owns the chip set, its order, the
labels, which selections are legal, how a selection survives a place being
deleted (`keep/2`), and what it means to a query (`query_opts/1`). A screen
chooses only where to put the row and what tag to wrap a value in. That is the
guarantee expressed as code rather than as a promise.

**Where the shared selection lives, and why not `Mob.State`.** `Mob.State` is
the framework's own store for UI choices and would have been the obvious home,
but two things argued against it. It is DETS-backed and survives app kills, so
a filter chosen once would silently narrow the list on a later launch — a
behaviour nobody asked for. And `Mob.ScreenCase` opens it as *one globally
named store shared by concurrently running screen tests*
(`screen_case.ex:56-66`), so screens writing a filter into it would leak
between tests. Instead the selection travels the way `today` and `notify`
already do: down through `push_screen/3` params, and back up through `notify`
as `{:filter_changed, selection}`. That mechanism was already in place and
already tested, and it scopes the sharing to exactly the two screens named.

**The label is the user's own string.** "Sin clasificar" is rendered verbatim,
as they quoted it, and sits among their Spanish place names (dietética,
farmacia, limpieza, super) while the rest of the chrome is English. That is a
mix; it stands because they wrote it, and it is listed with the other six
interpretations still awaiting a yes or no.

**13 new tests**, at both levels: `Purchasing` for the `:none` clause including
the retired split and that `nil` ≠ `:none`, and both screens for the chip set,
filtering, the selection arriving in push params, the report back, and a filter
whose place is deleted falling back to everything. **284 passing**, Credo
clean, no warnings.

**Deploy note:** adding a module means the BEAM cannot hot-swap, so this push
**restarted the app** rather than loading into it. Screens do not persist
(`use Mob.Screen` defaults `vsn: 0`, so `persist` is false), so a restart
returns to the root.

**L27 — Delete is offered on active items only (2026-12-16).**
User request, verbatim: *"let's remove the delete button for the items that
have soft delete (\"retire\")"*. Read as: an item that has already been
retired no longer offers Delete. Active rows are unchanged.

The reasoning the request is built on: retiring **is** the soft delete, so on
something already retired a Delete button is one of two bad things. Usually it
is a button that can only fail — `delete_item/1` refuses the moment anything
has been bought against the item, and having bought something is the usual
reason a thing gets retired at all. Otherwise it is a destructive escape hatch
sitting beside an item the user has already put away.

Nothing becomes unreachable. A retired typo — an item with no purchases — is
still removable: restore it, then delete. A test pins that route, so the
escape hatch cannot be closed by accident later.

**Row buttons are now:** active → `Retire`, `Delete`; retired → `Restore`.

The `{:tap, {:delete, id}}` handler is untouched and still correct; only the
row stops offering the tap. The `:if` guard is on the `<Spacer>` as well as the
`<Button>`, or a retired row would carry a dangling 8dp gap after Restore.

**4 tests**, and they were worth writing: the suite passed unchanged after the
behaviour change, which means nothing had ever pinned which buttons a row
offers in either state. Now active, retired, the transition each way, and the
restore-then-delete route are all held. **288 passing**, Credo clean, no
warnings, hot-loaded onto the phone.

**L28 — Delete removed outright, a menu, an About screen, and versioning
(2026-12-16).**

**First, a correction I owe the record.** L27 read *"remove the delete button
for the items that have soft delete"* as "items already retired". The user then
reported still seeing Retire and Delete. They were right that nothing had
changed for them, and wrong about the cause: the build was live — a screenshot
of their phone showed the `Sin clasificar` chip from the previous commit — but
my change only touched *retired* rows, and all of their items are active. Asked
where Delete should live, they chose **remove it entirely**, with the
consequence stated up front: a mistyped item can now never be erased, only
retired, so it stays in the Retired section for good. That is their call, made
with the trade-off in front of them.

Rows are now simply: active → `Retire`, retired → `Restore`. The alert, the
`pending_delete` and `error` assigns, and the `:has_purchases` message all go
with the button. `Purchasing.delete_item/1` **stays**, uncalled by any screen:
its refusal encodes a real fact about the schema — `purchases.item_id`
cascades — and that is worth keeping stated and tested whether or not a button
points at it.

**A menu, because Mob has none.** `guides/events.md` is explicit that there is
no "core picker, menu, or segmented-control primitive", so the top-right `⋯` is
an ordinary `<Button>` opening `Mob.Alert.action_sheet/2`. Bare atoms are safe
for its answers because the entries are fixed at compile time; the same would
not hold for a list built from the database, which is why the item form uses a
`<Sheet>` for places. The header became a `<Row>`: title column at `weight 1`,
trigger on the right.

**Versioning: one source, and a trap avoided.** `mix.exs` holds the version.
`RegularPurchases.Version.current/0` reads it back through
`Application.spec(:regular_purchases, :vsn)` — what the compiler recorded, not
a second copy someone must remember to update — and About renders it at
*render* time, so a hot-loaded build reports itself without being reopened.

`android/app/build.gradle` reads `versionName` out of `mix.exs` at configure
time. **`versionCode` is deliberately left as a literal integer**, because
`mix mob.republish --android` rewrites that line with the regex
`\bversionCode\s+(\d+)` (`mob.republish.ex:164`) and raises if it cannot
match — an expression there would break publishing. The split is also the
honest one: `versionCode` counts uploads to Play, which is not the same thing
as a release of this app.

Proven end to end rather than assumed: `mix.exs` says `0.1.0`, and after a
native build `adb shell dumpsys package` reports `versionName=0.1.0`, where it
had said `1.0` before.

**8 new tests.** About renders, says what the app is, shows the compiled
version, and — the one that matters — asserts that version equals the string
parsed straight out of `mix.exs`, so the two can never drift silently. Plus the
menu's contents, that About opens from it, and that no row anywhere offers
Delete. **292 passing**, Credo clean, no warnings.

**Still unversioned in any released sense:** there is no CHANGELOG and no tag.
Say the word and `0.1.0` can be tagged with release notes generated from the
work-unit commits on this branch.

**L29 — the versioning rule, written down (2026-12-16).** The user's words:
*"start at version 1.0.0, app is already usable, and raise one minor version
for every commit that implements a new feature, raise the patch version or
every commit that fixes a bug but doesn't add or change functionality. If minor
version ever reaches 99, then we increase the major version. Save that rule
somewhere in our docs"*.

Saved in **`AGENTS.md`**, under a new `## Versioning` heading next to
`## Commits`, because Rule 0 makes that file the single home for rules and this
one governs how commits are made. `mix.exs` moves from `0.1.0` to `1.0.0`.

The rule as recorded: minor for a feature commit, patch for a bug fix that adds
and changes nothing, major when the minor would pass 99, and **nothing at all**
for docs, tests, refactors or chores — the bump rides in the same commit as the
change it describes. Patch resets on a minor bump; both reset on a major.

Two notes were added that the request did not spell out, because a later reader
would otherwise get them wrong:

* **This is not SemVer and must not be "corrected" into it.** SemVer spends the
  major number on breaking changes to a published API. This app has no API and
  no consumer but its one user, so that signal would never fire and the major
  would sit at 1 forever. Here it is an odometer that rolls when the minor runs
  out of room. Breaking changes belong in the commit message, where someone
  will actually look.
* **A commit that both fixes a bug and adds a feature takes the minor bump** —
  and is usually two commits wearing one hat.

`versionCode` is explicitly excluded in the same section, with the reason, so
nobody later tries to tie it to the semantic version and breaks
`mix mob.republish --android`.

**No test change was needed, and that is the point of the test written in L28.**
`about_screen_test.exs` parses the version straight out of `mix.exs` and
asserts the rendered string matches, so it followed `0.1.0 → 1.0.0` on its own.
A test that had hardcoded `"0.1.0"` would have failed here and taught nothing.

Verified on the device after a native build: `adb shell dumpsys package` now
reports `versionName=1.0.0`. **292 passing**, Credo clean.
