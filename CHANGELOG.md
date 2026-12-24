# Changelog

All notable changes to this project are documented here. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning: docs/versioning.md.

## [Unreleased]

### Changed
- CI runs `make check` on the maintainer's self-hosted Mac runner pool (`runs-on: trillium-macos-sim`) instead of GitHub-hosted `macos-latest`. The job installs nothing on the shared Mac, names any missing tool, runs the simulator tests on a throwaway iPhone simulator from `scripts/ci-simulator.sh` that it deletes afterwards, and stops `make check` after 30 minutes and each simulator step after 5. The job keeps GitHub's default time limit, because the wait for the pool Mac's simulator turn lock counts toward it. `make ci-simulator-test` (in `make check`) covers the simulator script with a stubbed `xcrun`.
- Phone delivery is automatic over Tailscale: `make ship-gate` then `make stable-install` (and `make beta`) run `scripts/install.sh` under `scripts/phone-session.sh`, which takes `~/.fm-phone-lock` and runs `DEVICE_ID="$(phone-reach --wait 120)"` before any `devicectl`/`xcodebuild` device call; no link, no tap, no device id to configure. The same-Wi-Fi/`DEVICE_ID` configuration path is removed. `make ota` / `make ota-serve` stay only as a labelled non-captain fallback.
- `scripts/install.sh` exports `PHONE_REACH_LOCKED_OK=1` before its phone-session exec, so both `phone-reach` calls accept a locked iPhone instead of stopping a hand-started install. It takes effect once the dotfiles `phone-reach` build that reads the variable is installed.

### Added
- OTA publishing (non-captain fallback, not the captain's install path): `make ota` (gated, ad-hoc `.ipa` + `itms-services` manifest + install page + 3-build rollback into `~/ota/pocketpalette`), `make ota-serve` (`tailscale serve --https=8782` over a loopback server on 8792, never Funnel), `make ota-test` (stubbed `xcodebuild`, in `make check`), and `docs/ota.md`. Ported from firstmate-share.
- Minimum-good-version check: `RootView` reads `MIN_VERSION_URL` (Info.plist `MinVersionURL`) at launch and when the app comes to the front and shows the broken-build screen on `.broken`; `.ok` and `.unknown` (unreachable file, bad status, parse error, 3 s timeout) show the normal UI. `MinVersionPolicy` and `BrokenBuildScreen` vendored from parrot-kit 7675044 (MIT). `-FMForceBroken` forces the screen; the ship gate's `scripts/smoke.sh` requires it to render. Single-host App Transport Security exception generated from `SIDE_HOST` (set in the gitignored `Config/Local.xcconfig`) (`NSExceptionAllowsInsecureHTTPLoads` only).
- Phone sessions (runbooks-84o rule 5): `scripts/phone-session.sh` / `make phone-session CMD='...'` runs a device command under `~/.fm-phone-lock`, records the installed apps, and on exit, INT, TERM or timeout reinstalls the last known good stable build if it changed, verifying with `devicectl device info apps`; an unreachable phone writes `~/.fm-phone-restore-pending` and the next session retries first. Tested with a stubbed `xcrun` (`scripts/test-phone-session.sh`, `make phone-session-test`).
- Beta flavour (runbook rule 1): `Config/Beta.xcconfig`, build configuration `Beta`, scheme "PocketPalette Beta" covering the app and its widget, bundle id `com.trillium.pocketpalette.beta` (widget `.beta.widget`), its own App Group and widget link scheme (`pocketpalette-beta`), display name "PocketPalette β", a `BETA` compile condition and a β BETA icon; the default scheme stays stable.
- `make beta` and `make stable-install` (rules 2 and 4), via `scripts/install.sh`: install with `xcrun devicectl` on `DEVICE_ID`; the stable install refuses without a `make ship-gate` pass for the clean HEAD; each install appends a line to the `LEDGER`.
- `make ship-gate` (`scripts/ship-gate.sh`, `scripts/smoke.sh`): unmerged-branch check (`make unmerged`), tip and clean tree, `make check`, then a simulator smoke run of the built app, which prints `FMSelfCheck: ok` under `-FMSelfCheck 1`.
- Tests in `make check`: `scripts/test-beta.sh`, `scripts/test-ship-gate.sh` (gate refusals, `stable-install` pass check and `beta` with `devicectl` stubbed), `scripts/test-unmerged-branches.sh`, `SelfCheckTests`.

### Fixed
- `scripts/check-secrets.sh` blocks a private key or JWT near the top of a large file. It could report such a file as clean, because `grep -q` in a pipe under `pipefail` loses its match when the writer dies of SIGPIPE. `make secrets-test` (in `make check`) covers it.
- `scripts/check-secrets.sh` blocks a private key or JWT in a file with a non-ASCII name, and applies its filename rule to such names (`β.p8`). It read git's quoted path output, so a name like `notes β.txt` named no file and matched no rule; it now reads `-z` output, and lowercases names byte-wise so a Latin-1 name keeps its extension. `make secrets-test` covers both.
- `make shell` passes on shellcheck 0.12.0 (SC2337): the same pattern is gone from `scripts/doctor.sh`, `scripts/test-beta.sh` and `scripts/version.sh`.

### Changed
- The App Group and the widget link scheme now come from `APP_GROUP_ID` / `PALETTE_URL_SCHEME` in `Config/*.xcconfig` (entitlements and Info.plist) instead of being hardcoded; stable values are unchanged.

### Fixed
- `git push` from a linked worktree with the hooks on (`make hooks`) no longer lets `make check` write to the repository. git runs the pre-push hook with `GIT_DIR` set there, so the tests' throwaway `git -C` repositories were this one: they added commits, tags and branches and set `core.bare=true`, which broke `git status` in the main checkout. `.githooks/pre-push` now clears every variable `git rev-parse --local-env-vars` names before `make check`; `make pre-push-test` (in `make check`) pushes from a worktree of a throwaway copy and checks nothing changed.

## [0.2.0] - 2026-10-20

### Added
- Initial public release of PocketPalette: voice command palette that runs commands on a Mac engine.
- Reference Mac demo engine, dependency-free (`make demo-engine`).
- Semantic versioning from git tags: `scripts/version.sh`, `scripts/release.sh`, `docs/versioning.md`; version shown in Settings > About.

### Changed
- Version and build number are stamped automatically from git; `make bump` is removed.
