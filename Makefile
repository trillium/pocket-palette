SHELL := /bin/bash
# One line per beta / stable-install (devicectl over Tailscale via phone-reach), tab-separated: time, device, bundle id, commit, build, gate pass (yes|no).
LEDGER ?= $(HOME)/.ios-install-ledger.tsv
SCRIPT_FILES := $(wildcard scripts/*.sh) $(wildcard .githooks/*)

.PHONY: help doctor generate build device-compile test ota-test ota ota-serve beta-test ship-gate-test unmerged-test unmerged ship-gate pre-push-test phone-session-test ci-simulator-test phone-session beta stable-install archive archive-unsigned upload version release test-version check lint shell secrets secrets-test hooks clean
help: ## list targets
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | sed -E 's/:.*## /\t/'

doctor: ## check Xcode, tools, identity, signing prerequisites (SIGNING=1 makes signing items fatal)
	scripts/doctor.sh $(if $(SIGNING),--signing)
generate: ## generate the .xcodeproj from project.yml
	scripts/version.sh --write
	xcodegen generate
build: ## simulator build, no signing
	scripts/build.sh
device-compile: ## iphoneos-SDK compile check, signing disabled
	scripts/build.sh --device
test: ## unit tests on an iOS simulator
	scripts/test.sh
version: ## print the version derived from git tags
	@scripts/version.sh --full; scripts/version.sh
release: ## cut a release: make release LEVEL=major|minor|patch (see docs/versioning.md)
	scripts/release.sh $(LEVEL)
test-version: ## unit tests for scripts/version.sh
	scripts/test-version.sh
ota-test: ## make ota publishing with xcodebuild stubbed (never signs or serves)
	scripts/test-ota.sh
beta-test: ## the beta configuration resolves to the .beta id (app and widget), name, icon, App Group and BETA condition
	scripts/test-beta.sh
ship-gate-test: ## ship gate refusals and the devicectl dev targets with stubbed xcodebuild and devicectl
	scripts/test-ship-gate.sh
unmerged-test: ## unit tests for scripts/unmerged-branches.sh
	scripts/test-unmerged-branches.sh
pre-push-test: ## a push from a linked worktree leaves the repository's branches, tags, config and index as they were (real push to a local bare remote)
	scripts/test-pre-push.sh
phone-session-test: ## the phone-session wrapper: lock, restore check, unreachable marker, timeout (xcrun stubbed, temp HOME)
	scripts/test-phone-session.sh
ci-simulator-test: ## CI's throwaway simulator: runtime pick, create and delete (xcrun stubbed)
	scripts/test-ci-simulator.sh
unmerged: ## list fm/*, macbook/*, macbook-wip/* branches with commits not on main (UNMERGED_ARGS=--all scans every app repo); exit 1 if any
	scripts/unmerged-branches.sh $(UNMERGED_ARGS)
ship-gate: ## prove an integrated head: unmerged-free, HEAD = main tip, clean tree, make check, built-app smoke; writes build/ship-pass/<sha>.json
	scripts/ship-gate.sh
ota: ## NON-CAPTAIN FALLBACK, never the captain's install path: gated ad-hoc .ipa + itms-services manifest into OTA_DIR (docs/ota.md)
	scripts/ota.sh
ota-serve: ## non-captain fallback: serve OTA_DIR over tailnet-only HTTPS :8782 (tailscale serve, never Funnel); idempotent (docs/ota.md)
	scripts/ota-serve.sh
beta: ## build the Beta scheme and install it on the phone over Tailscale (phone-session + phone-reach); no gate
	INSTALL_LEDGER=$(LEDGER) scripts/install.sh beta
stable-install: ## THE captain's install: automatic over Tailscale, no link, no tap; REFUSES without a ship-gate pass for HEAD (run make ship-gate first); appends to LEDGER
	INSTALL_LEDGER=$(LEDGER) scripts/install.sh stable
phone-session: ## run CMD under the phone lock with DEVICE_ID from phone-reach; afterwards restore the stable app if it changed (README: Phone sessions)
	@test -n "$$CMD" || { echo "usage: make phone-session CMD='...'" >&2; exit 2; }
	INSTALL_LEDGER=$(LEDGER) scripts/phone-session.sh bash -c "$$CMD"
archive: ## signed release archive (needs Apple signing; see docs/signing.md)
	scripts/archive.sh
archive-unsigned: ## unsigned archive: proves it compiles, cannot be uploaded
	SIGNING=none scripts/archive.sh
upload: ## TestFlight upload; DRY RUN unless CONFIRM=1
	CONFIRM_UPLOAD=$(if $(CONFIRM),1,0) scripts/upload.sh

check: shell lint secrets secrets-test test-version ota-test beta-test ship-gate-test unmerged-test pre-push-test phone-session-test ci-simulator-test demo-engine-test test ## the single green gate; must pass at every commit
shell: ## syntax + shellcheck
	@for f in $(SCRIPT_FILES); do bash -n "$$f" || exit 1; done
	shellcheck -x $(SCRIPT_FILES)
lint: ## swiftlint, warnings are errors
	swiftlint lint --strict --quiet
secrets: ## block signing material and credentials in tracked files
	scripts/check-secrets.sh --tracked
secrets-test: ## the secrets check blocks a credential at the top of a large file and in a file with a non-ASCII name
	scripts/test-check-secrets.sh
demo-engine: ## run the reference Mac engine (HOST=<tailnet ip> PORT=7777 DRY_RUN=1); see tools/demo-engine/README.md
	python3 tools/demo-engine/engine.py --host $(or $(HOST),127.0.0.1) --port $(or $(PORT),7777) $(if $(DRY_RUN),--dry-run)
demo-engine-test: ## unit tests for the reference engine
	python3 -m unittest discover -s tools/demo-engine -q
hooks: ## enable .githooks for this clone
	git config core.hooksPath .githooks
clean:
	rm -rf build *.xcodeproj
