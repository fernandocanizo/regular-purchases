# Regular Purchases — Design

- **Date:** 2026-12-15
- **Status:** Approved, pending implementation plan
- **Platform:** Android only
- **Stack:** Elixir + [Mob](https://mobframework.com) (BEAM on device, rendering to Jetpack Compose), Ecto + `ecto_sqlite3`
- **Test runner:** `mix test` (ExUnit), plus `Mob.Test` over Erlang distribution for on-device checks

## 1. Objective

A personal Android app that tracks recurring purchases and the money spent on them. Two jobs in one:

1. **Checklist** — record whether this month's regular items have been bought, and list what is still outstanding, filterable by the place of purchase.
2. **Expense record** — capture what each purchase cost, so monthly spend and cost-of-living variation can be reviewed later.

It is deliberately *not* a general-purpose expense tracker. One-off purchases are out of scope for now.

## 2. Requirements

Each requirement quotes the user's own words where they were decisive.

### S1 — Items are recurring, with a period in whole months

Default period is one month and must not be required at input time. Longer periods are chosen from a dropdown of month counts (1, 2, 3, …).

> "the default is each month, but some things I buy them every two months or whatever, so I need to have the option to specify the period, even when the default is a month and I want it not to be required to ease the input of new data"

> "Also a deployable menu with number representing months: 1, 2, 3, etc."

### S2 — Periods are calendar-anchored

A period is a calendar month bucket (`2026-12`), not an offset from a timestamp. "What is still to buy" is a set difference between the periods that should have been settled and the periods that have been. No wall-clock arithmetic, no timezone handling in the due logic.

### S3 — Re-anchoring is a per-item property

Set when the item is created or edited. Two kinds:

- **Consumable (re-anchors).** The clock restarts at purchase. There is only ever one outstanding period, and arrears can never accumulate.
- **Fixed schedule (does not re-anchor).** An external schedule keeps running regardless of when you pay. Each period is its own obligation, so unpaid periods accumulate.

> "if it's an utility bill, like gas for example, I may pay it later, already due, but the company will keep billing me on the same period basis, so for those kind of expenditures there's no need to re-anchor the thing. However, if it's a consumable, like omega3, then yes, we need to re-anchor it as it will be spend as I consume it. So maybe we will need a checkbox when setting up the list or adding a new item to tell if it's re-anchorable or not."

### S4 — Ticking an item is the purchase record; the price is optional

One action marks the item bought and creates the purchase row. The amount may be left empty and filled in later.

> "I may be in the supermarket, for example, buying several things, and I may not want to be bothered to enter the price right away. So let's make it optional: I may or may not enter the price when I tick it."

> "I must have the option to later look at bought things and edit the price"

> "I will eventually fill the price data"

Consequence: the app must make missing prices *visible*, not merely editable. A dedicated view lists purchases with no amount, and the home screen carries a count badge.

### S5 — Arrears show as one line per unpaid period

A fixed-schedule item that is behind produces a separate settleable line for each unpaid period, each with its own price. December shows `Gas — November` and `Gas — December` as two distinct things.

Rationale: spend is attributed to the period it covers, not the day it left the account. This is what keeps the month-to-month chart honest.

### S6 — Filtering by category, where a category is the place of purchase

> "in general the filters are associated to the place where I buy the stuff, so if I'm going to the farmacy, I'd like to only see the things that can be bought in a farmacy"

Examples given: farmacy, dry fruits, general provisions. Utility bills form a natural further category.

### S7 — Gestures

Swipe-right marks an item bought for the month, in addition to a checkbox.

> "besides the checkbox to tick, make slide-right to also mark an item bought for that month"

**Unverified.** Mob's support for swipe actions on list rows has not been confirmed. `Mob.Test.swipe/5` exists for driving tests, which is not the same as a gesture handler. See Spike 2.

### S8 — Money is stored as integer cents

Column name `amount_cents`, nullable, fixed scale of 100. Conversion happens only at the UI boundary.

> "yes, they do have cents, but they are pretty rare these days because inflation, however some bills still have them, keep amount_cents"

### S9 — Two exports

- **CSV** — human-readable, opens in a spreadsheet, guards against lock-in.
- **The SQLite database file itself** — the only export that actually restores.

> "Yes to the CSV export. I'd also like to be able to export the SQLite file as is."

## 3. Data model

| Table | Columns |
|---|---|
| `categories` | `id`, `name`, `position` |
| `items` | `id`, `name`, `category_id`, `period_months` (default 1), `schedule_kind` (`:consumable` \| `:fixed`), `anchor_period`, `active`, timestamps |
| `purchases` | `id`, `item_id`, `period`, `purchased_on`, `amount_cents` (nullable), `note` (nullable), timestamps |

### Design notes

**`period` is a `Date` pinned to the first of the month.** Mob requires Elixir 1.19+, which has `Date.shift/2`, so `Date.shift(period, month: n)` crosses year boundaries correctly. This avoids both `yyyymm` integer arithmetic (which breaks at December) and opaque month-index encodings (which are unreadable when inspecting the database by hand).

**`purchase.period` is distinct from `purchase.purchased_on`.** The period is the obligation being settled; `purchased_on` is the day it actually happened. S5 is the reason these must be separate fields.

**`anchor_period` carries two meanings**, documented here because it is a deliberate overload: for `:fixed` items it defines the schedule track; for `:consumable` items it is the first due month before any purchase exists.

**`active` rather than deletion**, so retiring an item preserves its purchase history.

**No unique constraint on `(item_id, period)`.** Paying a bill twice, or buying a second bottle in the same month, are real events worth recording. "Settled" means at least one purchase exists for that period.

**`amount_cents` is an `:integer`, never Ecto's `:decimal`.** This is not stylistic — `:decimal` is unsafe on this adapter. See Risk R1.

## 4. The scheduling rule

All the interesting behaviour lives in one pure function:

```elixir
Schedule.outstanding(items, purchases, as_of_month) :: [outstanding_line]
```

- **`:fixed`** — every period on the track `anchor, anchor + p, anchor + 2p, …` that is `<= as_of_month` and has no purchase becomes its own line. Arrears accumulate.
- **`:consumable`** — `next_due = last_purchase_period + p`, or `anchor` if never bought. One line if `next_due <= as_of_month`. Never more than one.

Settling differs by kind:

- **`:fixed`** settles the specific period named on the line. November's payment stays in November's bucket.
- **`:consumable`** settles the current month, and the clock re-anchors from there, so the spend lands in the month it was actually paid.

No database access, no clock reads, no Mob. It takes data and returns data, which makes it testable with plain ExUnit on a laptop. Every bug in this application will live in this function, so it gets the real test suite:

- period boundary crossings (December → January, multi-year gaps)
- a fixed item never paid for many periods
- a consumable bought early, late, and exactly on time
- an item whose period changes after purchases exist
- an inactive item with history

### Editing the period (decided 2026-12-16)

For a `:fixed` item the track is derived from `anchor_period`, and editing `period_months` **re-derives the whole track from the anchor**, not from the last purchase.

> "editing :fixed items re-derives from anchor period"

Consequence, stated because it surprises people: a quarterly bill anchored in January and paid in January and April, switched to monthly in June, immediately owes February, March, May and June — those months were never on the quarterly track, so nothing settles them. That is the honest reading (the bill was monthly all along), but it means editing a `:fixed` period can conjure arrears. Moving `anchor_period` is how you say "it only became monthly in June".

`:consumable` is unaffected: once a purchase exists the anchor is ignored and the next due month comes from the last purchase.

## 5. Screens

| Screen | Purpose |
|---|---|
| **Pending** (home) | Outstanding lines for the current month. Category filter chips. Checkbox or swipe-right to settle, with an optional price field. Badge showing the count of purchases missing a price. |
| **Items** | Add and edit: name, category, period dropdown, consumable/fixed toggle, active flag. |
| **History** | Purchases by month, with inline price editing. |
| **Missing prices** | Purchases where `amount_cents IS NULL`. The working surface for S4. |

## 6. Export

### CSV

A flat join of purchases with item and category names, one row per purchase, written via `Mob.Files` and handed to `Mob.Share`.

### SQLite file

**Not a file copy.** `ecto_sqlite3` defaults `journal_mode` to `:wal`, so recent commits can live in the `-wal` sidecar. Copying `regular_purchases.db` alone can produce a database that passes an integrity check while missing the most recent rows — a silent failure, and therefore the worst kind.

The export runs:

1. `VACUUM INTO '<dest>'` — a consistent single-file snapshot of the live database. Requires SQLite ≥ 3.27; the destination must not already exist.
2. `PRAGMA integrity_check` on **the copy**, not the original.
3. Hand to `Mob.Share`.

A backup that has not been verified is not a backup, so step 2 stays.

**To confirm during Spike 1:** the SQLite version that matters is the one `exqlite` bundles and compiles for the device, not the host's `sqlite3` binary. Verify it is ≥ 3.27 (almost certainly true, but it gates the whole approach).

## 7. Module structure

```
lib/regular_purchases/
  purchasing/
    schedule.ex        # outstanding/3, next_due/2 — pure, zero deps, heavily tested
    item.ex
    category.ex
    purchase.ex
    purchasing.ex      # context: queries and commands
  export/
    csv.ex
    sqlite_snapshot.ex
  repo.ex
lib/regular_purchases_ui/
  pending_screen.ex
  items_screen.ex
  history_screen.ex
  missing_prices_screen.ex
```

The domain core knows nothing about Mob. `schedule.ex` knows nothing about Ecto either.

## 8. Toolchain

Verified against this machine (Arch Linux) on 2026-12-15. **The user installs these; the agent does not.** `mise` is not to be used on this machine, so Mob's `mise install` instructions are translated to distro packages below.

### Already present

Android SDK at `/opt/android-sdk` (`ANDROID_HOME` set, group `android-sdk` writable), `platform-tools/adb`, `cmdline-tools/latest/bin/sdkmanager`, build-tools 36.0.0, platforms android-34/35/36, `sqlite 3.54.0`, `git`, `yay`.

### To install

| Need | Mob requires | Available | Action |
|---|---|---|---|
| Zig | `0.17.0` exactly | `extra/zig 0.17.0-1` | `sudo pacman -S zig` |
| Elixir / Erlang | Elixir 1.19+; tested on Erlang 29.1.2, Elixir 1.20.0-otp-29 | `extra/elixir 1.20.4-1`, `extra/erlang 29.1.1-1` | `sudo pacman -S elixir` (pulls `erlang`) |
| JDK | Java 17–21 | JDK 25 and 27 installed, **27 is default** | `sudo pacman -S jdk17-openjdk`, then set `JAVA_HOME` **per shell** |
| Android NDK | `27.2.12479018` exactly | `28.2.13676358` installed | `sdkmanager --install "ndk;27.2.12479018"` |

**The JDK is the sharp edge.** Java 27 is well outside Mob's supported range and Gradle will reject it. Do **not** run `archlinux-java set` — that would change the default for Flutter and everything else on this machine. Use a per-shell `JAVA_HOME=/usr/lib/jvm/java-17-openjdk` instead.

**The NDK is a genuine mismatch.** Mob's prebuilt OTP runtime is built against 27.2.12479018. NDKs install side by side under `ndk/<version>/`, so adding 27.x leaves the existing Flutter setup untouched.

Erlang 29.1.1 is one patch behind Mob's tested 29.1.2. Accepted; flagged as the one deviation to watch if the runtime misbehaves.

System `gradle` is absent and probably unnecessary, since Android projects use the Gradle wrapper. Confirm in Spike 1.

### Why Zig is needed

Mob's docs state exactly one purpose, in `agentic_coding.html`: *"Zig for the Android NIF build, a JDK for Gradle."* Mob generates `priv/generated/driver_tab_android.zig` dispatch tables for any NIF added via `mob.add_nif`, *"regardless of `--type`"*, which suggests Zig is the generated native glue layer rather than merely an optional authoring language — though the docs do not say so outright, and never explain how Zig and the NDK divide the work. This app needs no NIFs, so Zig may be inert for us; the docs do not say whether a NIF-free app can skip it, so it gets installed.

## 9. Spikes, before any feature work

### Spike 1 — Toolchain on Arch

Install the table above, then `mix mob.new regular_purchases --android`, `mix mob.install`, `mix mob.deploy --native --device <serial>`. **Until hello-world runs on the actual phone, everything in this document is theory.** Also confirm: whether a NIF-free app really needs Zig, whether system Gradle is needed, and `exqlite`'s bundled SQLite version.

### Spike 2 — Swipe gestures (S7)

Read `deps/mob/guides/events.md` and `components.md` and establish whether Mob exposes swipe actions on list rows. If it does not, the checkbox ships and swipe-right is deferred. S7 is the only requirement at risk of not being deliverable.

## 10. Agent tooling

Not hand-written. After `mix deps.get`, generate it from the pinned dependency:

- Mob ships `deps/mob/usage-rules.md` and `deps/mob/guides/*.md` (from mob 0.9.17 on), plus `mix hex.docs fetch mob` for offline docs matching `mix.lock`.
- [`usage_rules`](https://github.com/ash-project/usage_rules) v1.3.1 generates `.claude/skills/*/SKILL.md` from dependency usage rules, ships built-in `:elixir` and `:otp` rule sets, can target `CLAUDE.md`, and offers `mix usage_rules.sync --check` for CI staleness detection.

A hand-written knowledge file would go stale against a framework that breaks API in minor versions, and a stale skill is worse than none — it produces confident wrong answers instead of appropriate uncertainty.

Above the managed markers, a short procedural block addressing Mob's own warning about agents:

> "LLMs have extensive training data on `xcrun simctl`, `adb`, UIKit, and Jetpack Compose testing patterns" and "will reach for that toolbox instinctively."

Rules to encode: inspect through `Mob.Test` over Erlang distribution (`mix mob.connect --no-iex`), not `adb screencap`; `Mob.Test.tap/2` returns `:ok` whether or not a handler matched, so verify by reading state; use docs matching `mix.lock`.

`adb-mcp` is **not** adopted — Mob's own docs describe the npm package as deprecated.

## 11. Risks

**R1 — Ecto `:decimal` is unsafe on this adapter.** `ecto_sqlite3`'s `data_type.ex` declares `column_type(:decimal, nil), do: "DECIMAL"`. SQLite affinity rule 5 gives `DECIMAL` **NUMERIC affinity**, and NUMERIC affinity converts well-formed numeric text to INTEGER or REAL on storage. The adapter writes exact text via `Decimal.to_string/2`, and SQLite rewrites it: `"123.45"` becomes a binary64 double, `"500.00"` becomes integer `500` with the scale gone. Reads then pass through `Decimal.from_float/1`, and `type(x, :decimal)` in a query compiles to `CAST(... AS REAL)`. The adapter's own source comment claiming *"SQLite will not coerce any stored value"* contradicts SQLite's documentation.

*Mitigation:* integer `amount_cents`. INTEGER affinity stores without conversion. **Verified by reading source and SQLite's datatype documentation, not by executing a test** — confirm empirically in Spike 1.

**R2 — Mob is pre-1.0 and single-maintainer.** Self-described as *"A prototype, not a product"* and *"v0.9 and pre-1.0. Breaking changes land in minor versions."* Active (0.9.42, 789 commits, 35 in the week to 2026-12-12), MIT licensed. *Mitigation:* pin `mix.lock`, read release notes before upgrading, keep the domain core free of Mob so it survives a framework change.

**R3 — No charting components.** Phase 2 wants pie charts and a yearly view. `Mob.Canvas` and `Mob.WebView` are candidate routes, neither verified. *Mitigation:* deferred to a phase-2 spike; CSV export means the data can be charted elsewhere meanwhile.

**R4 — Minimum Android API level is undocumented.** Not stated anywhere in Mob's docs. *Mitigation:* Spike 1 establishes it empirically on the target device.

**R5 — Inflation distorts year-over-year comparison.** The user's currency inflates meaningfully, so a nominal cost-of-living chart will largely show inflation rather than changes in consumption. Flagged, undecided. No schema impact if addressed later.

## 12. Out of scope

- **One-off purchases.** Explicitly deferred: *"I don't plan to make it a general purpose all-expenses registering app, so one-off purchases are off for the time being, but don't make it a written-in-stone rule, I may change it later."* Nothing in this schema blocks adding them.
- **Charts and graphs** — phase 2.
- **Multi-currency**, sync, and any server component.
- **iOS** — not a target, ever.

## 13. Delivery

Branch per feature; `main` holds this spec. Work-unit commits of roughly 400 authored changed lines, tests and docs alongside the behaviour. Push, pull requests and merges remain the user's decisions.

Dependencies are installed by the user, never by the agent, and never with `mise`.
