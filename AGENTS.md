# AGENTS.md — flc-ka-regular-purchases

**This file is the single source of truth for agent instructions in this repository.**

## Rule 0 — where rules go

`CLAUDE.md` contains nothing but a pointer to this file, and it stays that way.

If the user says *"add this rule to CLAUDE.md"*, or names any other agent instruction file, **add the rule here, to `AGENTS.md`, and only here.** Do not copy it into `CLAUDE.md`, do not duplicate it, and do not expand `CLAUDE.md` beyond its single pointer line. The same applies to any future `.cursorrules`, `GEMINI.md`, `.github/copilot-instructions.md` or equivalent: they point here, they never hold content.

One file, one truth. Duplicated instructions drift, and drifted instructions are worse than none.

## Project

An Android app that tracks recurring purchases and what they cost. Part checklist, part expense record.

Design spec: `docs/superpowers/specs/2026-12-15-regular-purchases-design.md`. Read it before implementing anything — it carries the domain rules, the verified technical findings, and the open questions.

**Stack:** Elixir + [Mob](https://mobframework.com) (BEAM on device, rendering to Jetpack Compose), Ecto + `ecto_sqlite3`.

## Platform

**Android only. Never iOS.** Do not add iOS targets, do not suggest Apple platforms, and do not treat a framework's iOS support as an advantage. Mob generates with `--android`; keep it that way.

## Finding accurate Mob documentation

Mob is pre-1.0 and **breaks API in minor versions**. Its own words: *"v0.9 and pre-1.0. Breaking changes land in minor versions."* Never answer from training data — this framework postdates most of it, and Context7 has no coverage of it.

Read, in this order, always matching the version in `mix.lock`:

1. `deps/mob/usage-rules.md` — the short rules (screens, async loading, lists, navigation, testing)
2. `deps/mob/guides/*.md` — the full guides
3. `mix hex.docs fetch mob` — offline docs for the pinned version
4. `h Mob.Socket.start_async` and friends in IEx — module docs

## Working with a running app

Mob's own guidance warns specifically about how LLMs behave here:

> "LLMs have extensive training data on `xcrun simctl`, `adb`, UIKit, and Jetpack Compose testing patterns" and "will reach for that toolbox instinctively."

So:

- **Do not** use `adb screencap`, `adb shell input`, or `xcrun simctl` as the primary way to inspect or drive the app.
- **Do** connect to the running Erlang node (`mix mob.connect --no-iex`) and use `Mob.Test` — `screen/1`, `assigns/1`, `tree/1`, `find/2`, `tap/2`, `type_text/2`, `settle/1`, `wait_for/2`.
- Call `Mob.Test.capabilities/1` first; probes vary by build.
- **`Mob.Test.tap/2` returns `:ok` whether or not any handler matched.** Success means a handler ran, not that the call returned `:ok`. Verify by reading state or receipts, never by the return value.
- Read node names from what `mix mob.connect` prints. Never hard-code a node name or port.
- A plain `iex -S mix` is not distributed; every call will answer `{:badrpc, :nodedown}`.

`adb-mcp` is **not** used in this project — Mob's docs describe the npm package as deprecated.

## Project conventions

- **Money is `amount_cents`, an integer, fixed scale of 100.** Never use Ecto's `:decimal`. Verified: `ecto_sqlite3` declares `DECIMAL` columns, SQLite gives those NUMERIC affinity, and NUMERIC affinity rewrites exact decimal text into a binary64 REAL (or strips the scale into an INTEGER). Integer columns get INTEGER affinity and round-trip safely. Details in the spec, risk R1.
- **Exporting the database is `VACUUM INTO`, never a file copy.** `journal_mode` defaults to WAL, so recent commits can live in the `-wal` sidecar; copying the `.db` alone can silently produce a database missing rows. Always `PRAGMA integrity_check` the copy afterwards.
- **A period is a `Date` pinned to the 1st of the month.** Shift with `Date.shift(period, month: n)`. No `yyyymm` integer arithmetic — it breaks at December.
- **`purchase.period` and `purchase.purchased_on` are different things.** The period is the obligation settled; `purchased_on` is when it happened. Never conflate them.
- **The domain core stays free of Mob and Ecto.** `lib/regular_purchases/purchasing/schedule.ex` is pure: data in, data out. It is where every bug in this app will live, so it carries the real test suite.

## Toolchain

- **Never use `mise`** on this machine. When upstream docs recommend it, translate to the distro package or a direct download.
- **Never install dependencies.** List the exact packages and commands, then stop and let the user run them.
- **Never run `archlinux-java set`.** The system default is Java 27 and other projects depend on it. Java 17 is selected per-shell via `JAVA_HOME`, handled by `.envrc`.
- Environment variables for this project live in `.envrc` (direnv). `MOB_BUNDLE_PREFIX` must never change — it is baked into the Android `applicationId`, which is the app's permanent identity on the device.

## Naming

| Identifier | Value |
|---|---|
| Repo / directory | `flc-ka-regular-purchases` |
| Mix/OTP app (`APP_NAME`) | `regular_purchases` |
| Android `applicationId` | `flc.ka.regular_purchases` |
| Launcher label | set via `android:label` in `AndroidManifest.xml` |

Hyphens are illegal in both the OTP app name and the Android `applicationId` (Android requires `[a-zA-Z0-9_]`, two or more dot-separated segments, each starting with a letter). The `flc-ka-` prefix appears verbatim only in the directory name and the launcher label.

## Testing

Test-first for behaviour changes: observe a failing test, implement, keep it green. `mix test` for the domain; `Mob.ScreenCase` and `Mob.Test` for screens. The pure scheduling function gets exhaustive coverage of period boundaries, multi-year gaps, items behind by several periods, and period changes on items with existing purchases.

## Commits

Conventional Commits. **Never add `Co-Authored-By` or any AI attribution.** Commit only when asked, except work-unit commits during authorized implementation on a feature branch. Push, pull requests and merges are the user's decision.

## Versioning

The version lives in **`mix.exs`** and nowhere else. `android/app/build.gradle` reads `versionName` out of it at configure time, and `RegularPurchases.Version.current/0` reads it back at runtime through `Application.spec/2`, so the About screen always shows the version of the code actually running.

Started at **1.0.0** on 2026-12-16, the app already being in daily use.

**Bump it in the same commit as the change it describes:**

| the commit | bump |
|---|---|
| implements a new feature | **minor** — `1.4.2` → `1.5.0` |
| fixes a bug, adding and changing no functionality | **patch** — `1.4.2` → `1.4.3` |
| minor would pass 99 | **major** — `1.99.7` → `2.0.0` |
| anything else: docs, tests, refactors, formatting, chores | **nothing** |

Patch resets to 0 on a minor bump; minor and patch both reset to 0 on a major bump.

**This is deliberately not SemVer, and must not be "corrected" into it.** SemVer spends the major number on breaking changes to a published API. This app has no API and no consumers but its one user, so that signal would never fire and the major number would stay 1 forever. Here it is an odometer: it rolls when the minor runs out of room. Record a breaking change in the commit message, which is where someone will actually look for it.

A commit that both fixes a bug and adds a feature is a feature commit — it takes the minor bump, and it is usually two commits wearing one hat.

`versionCode` in `build.gradle` is **not** part of this. Leave it as a literal integer: `mix mob.republish --android` rewrites that line with the regex `\bversionCode\s+(\d+)` and raises on anything else. It counts uploads to Google Play, which is a different thing from a release of this app.
