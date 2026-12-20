# Changelog

All notable changes to Advance will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Planned
- **Desktop Companion GUI**: Standalone graphical interface for visual system updates, health status, and one-click snapshot rollbacks.
- **Native Windows Port (Far Future)**: Support native Windows environments and package managers (Winget, Scoop, Chocolatey) alongside Linux/WSL.

## [0.16.0] — 2026-12-20

### Added
- **Full CLI Localization (`gettext`, English & Italian)**: Added GNU `gettext` localization across all CLI output, help text, prompts, and interactive FZF menus and wizards with graceful English fallback when `gettext` or a requested catalog is unavailable. Select a language temporarily with `-L, --lang <code|auto>` (or `ADVANCE_LANG`), persistently via `UI_LANG` in `config` or **Appearance → Language** in `advance config`, or automatically from the system locale. Ships with complete English (`en`) and Italian (`it`) catalogs.

### Changed
- **Faster Startup & Interactive Menu Performance**: Preloads compiled `.mo` translations into an in-memory cache (`$XDG_CACHE_HOME/advance/i18n/`) to eliminate per-string `gettext` subprocess overhead, defers manager catalog loading until needed for instant `--version`/`--help`/`changelog` startup, and caches manager probe states and preview panes in `advance config` for noticeably snappier FZF navigation.
- **Refined Terminal Layout, Spacing & Copy**: Standardized section headings, visual dividers, and paragraph spacing across CLI output and interactive menus, and proofread English and Italian wording throughout for clearer, more natural descriptions and prompts.

### Fixed
- **FZF Menu Preview Descriptions**: Fixed quoted FZF placeholders in `advance config`, manager management, and catalog menus so right-hand preview panes reliably display descriptions, settings, and execution plans.
- **Localized Formatting Safety**: Hardened localized `printf` formatting against leading dashes (`--`) in translated strings so banners and section headers render cleanly without option-parsing errors.

## [0.15.1] — 2026-12-04

### Fixed
- **Profile Group ID Pairing & Partial Readiness Notice**: Extracted profile Group IDs (`grp-...`) from pre-snapshot summaries when passing `--pre-id` to post-update snapshots so every configured profile target stays paired, warned when `checkpoint check --porcelain` reports `CHECKPOINT_GROUP_STATUS="partial"`, and documented `checkpoint --dry-run` (`-n`) alongside `advance --check` in `README.md`.

## [0.15.0] — 2026-12-04

### Added
- **Express & Comprehensive Custom Manager Wizard + Draft Recovery**: Rebuilt the Add Custom Package Manager wizard around an **Express** path (enter an update command and auto-infer the required binary, inline confirmation flags, and catalog recipe defaults) alongside a **Comprehensive** walkthrough with plain-language guides and copy-paste examples. Canceling or pressing Ctrl+C after making progress now offers `[C] Continue`, `[S] Save partial draft` (stored in `$XDG_STATE_HOME/advance/drafts/` to resume later), or `[D] Discard`.

### Fixed
- **Firmware & Pipx Update Check Counts**: Fixed `advance --check` reporting multi-line tree output as dozens of updates for Firmware (`fwupdmgr`) and reporting installed package counts as updates for Pipx (`pipx`). Firmware now runs non-interactively under `LC_ALL=C` and outputs one `<device> <current> -> <new>` line per available release; Pipx now reports **Always runs** (matching Apt) since `pipx` has no outdated-package check command.
- **`NO_COLOR` Preference Preservation & Attention Banner**: Setting `NO_COLOR` now disables ANSI colors across Advance output, attention banners, changelog formatting, package manager color flags, and `install.sh` without overwriting saved `USE_COLOR` preferences.

## [0.14.1] — 2026-11-23

### Added
- **Complete Short-Flag Parity**: Added short flag counterparts for every remaining CLI option, subcommand flag, and installer flag (`-r` for `--repair`, `-a` for `config export --all`, `-L`/`-C`/`-u`/`-a` for changelog selectors, `-p`/`-k`/`-n` for `uninstall`, and `-c`/`-C` for `bootstrap.sh`).

### Changed
- **Clearer README Examples**: Reorganized README documentation for plain-language clarity, pairing readable long flags with short shortcuts in Quick Start examples and fixing a minor README typo.

## [0.14.0] — 2026-11-23

### Added
- **Zero-Dependency Public Installer & Tarball Self-Update (`bootstrap.sh --with-checkpoint`)**: Public installations and self-updates now work using only `bash`, `tar`, and `curl` or `wget` (no `git` or `gh` required), while `.git` checkouts continue using fast-forward Git pulls. Enhanced `bootstrap.sh` with `--with-checkpoint`, `--no-checkpoint`, `-q`/`--quiet`, `-h`/`--help`, and an interactive prompt to install Checkpoint alongside Advance.
- **Clean Uninstaller (`uninstall.sh` / `advance uninstall`)**: Added a dedicated per-user uninstaller supporting `--dry-run`, `--keep-config`, `--purge`, and `-y`/`--yes`, automatically cleaning user systemd auto-update timers while preserving system packages, snapshots, custom managers, and overrides by default.
- **Self-Update Locking, Auto-Stash, Auto-Repair & `--repair`**: Added `flock` concurrency locking to self-update and background checks, interactive auto-stashing of uncommitted tracked changes, diverged-branch recovery guidance, automatic repair of missing symlinks or man pages, and `advance self-update --repair` (forwarded to companion Checkpoint).

### Fixed
- **Public HTTPS Credential-Helper Bypass & SSH Non-Interactive Guard**: Public HTTPS installations bypass local credential helpers automatically so stalled helpers (such as GitHub CLI) cannot block updates; background fetches use explicit refspecs, non-interactive askpass/batch SSH settings, and `flock` serialization.
- **Zsh PATH Configuration**: `install.sh` now adds `~/.local/bin` to `~/.zshrc` when present, matching `~/.bashrc`.

## [0.13.1] — 2026-11-19

### Added
- A standalone public installer supports first-time installation and repair when an older updater cannot finish.

### Fixed
- Apt now refreshes package lists on each normal update, including on Debian systems with stale indexes. Check-only runs report Apt as “Always runs”.
- **Incomplete Self-Update Installation Recovery**: Remember a failed installation after a successful Git pull and retry it on the next self-update, instead of incorrectly treating the update as complete.
- **Self-Update Cancellation and Local Work Protection**: Ctrl+C stops Git and its helper processes promptly. Self-update refuses detached HEADs, uncommitted tracked changes, missing origin, and invalid Git checkouts before pulling; failures retain their exit status.
- **Self-Update Connectivity and Authentication Errors**: Test the configured Git destination directly instead of unrelated connectivity probes; show Git errors and authentication guidance, and bound waits on connections or credential helpers.
- **Companion Update Failure Reporting**: Return a failure status and show a Checkpoint retry command when its update fails, including when Advance is already current.
- **Self-Update Source Preservation**: Self-update keeps the configured origin unchanged, even when agent configuration directories exist, and shows the source checkout and origin branch before pulling.

## [0.13.0] — 2026-11-12

### Fixed
- **Package Managers Menu Compatibility**: Fixed the menu closing immediately on older fzf versions that reject Ctrl+Up/Down. Alt+Up/Down remains available for reordering, and Ctrl+Up/Down is enabled when supported.

### Added
- **Smart Stalled-Command Timeout & Watchdog Supervisor (`STALL_TIMEOUT`, `-st`)**: Added inactivity watchdog monitoring during package manager update execution. When a command freezes (e.g. unreachable mirrors, hung TCP sockets, or silent prompts) and produces no output for the configured duration (global `STALL_TIMEOUT` or per-manager recipe, overridable via `-st`/`--stall-timeout`), Advance alerts the user with an audible bell and desktop notification, offering an interactive prompt: `[W]ait` (extend time), `[T]erminate` (cleanly kill process tree and escalate to recovery menu), or `[A]bort`. Seamlessly transitions into `[U]nlock` and `[E]dit` recovery if the terminated process leaves an orphaned lock file.
- **Advanced Manager Settings Wizard Expansion**: Extended the Add Custom Manager wizard (`Review & Save`), manager edit submenus, and manager import/export routines with dedicated configuration for per-manager `STALL_TIMEOUT` watchdog thresholds.
- **Global Stalled-Command Watchdog Preference**: Added interactive configuration for default `STALL_TIMEOUT` in `advance config` under Execution & Error Handling.

## [0.12.1] — 2026-11-03

### Fixed
- **Changelog Browser Preview Pane**: Resolved an issue where release notes failed to render in the right-hand preview pane of the interactive release notes browser (`advance changelog` and configuration menu) due to literal single-quote wrapping in AWK target variable passing.

## [0.12.0] — 2026-11-03

### Added
- **Orphaned Lock Detection & Recovery (`LOCK_FILE`)**: Added declarative `LOCK_FILE` support to package manager recipes (`pacman`, `yay`, `paru`, and custom managers). When an update fails and the lock file exists on disk, Advance verifies via `fuser`, `lsof`, and `pgrep` whether any process is actively holding it; if verified as an orphaned lock, skips futile auto-retries and offers a safe `[U]nlock` option in the escalation menu to remove the stale lock and retry immediately.
- **Interactive Command Editor on Retry (`[E]dit`)**: Added an `[E]dit` action to the failure escalation menu in `lib/retry.sh`. Pre-populates an interactive Readline prompt with the failing command string so users can tweak flags or parameters on the fly for that attempt without modifying catalog recipes.
- **Advanced Manager Settings Wizard Expansion**: Extended the Add Custom Manager wizard and manager edit submenus with dedicated configuration for existence-based orphaned lock files.

## [0.11.3] — 2026-10-28

### Fixed
- **Retry Escalation Box Formatting & Alignment**: Overhauled the error retry escalation box layout in `lib/retry.sh` with exact emoji display-width calculations, uniform border padding, and dynamic responsive auto-wrapping using terminal column detection.
- **Firmware Update Execution & Status Detection**: Wrapped `fwupdmgr` refresh and update sequence in POSIX shell wrapper (`sh -c`) to cleanly forward auto-confirm flags (`--assume-yes`) and handle up-to-date return codes (`2`), preventing compound group syntax errors. Expanded output noise filter regex to ignore up-to-date device headers and avoid false positive update notifications.

## [0.11.2] — 2026-10-24

### Fixed
- **Pre-Update Snapshot Progress Streaming**: Enabled real-time display of snapshot creation progress and phase banners during pre-update snapshots, matching the post-update snapshot visual feedback while preserving automated snapshot ID extraction for post-snapshot linking.

## [0.11.1] — 2026-10-23

### Added
- **Official Licensing (GNU GPLv3)**: Formally licensed the project under the GNU General Public License v3.0, adding official `LICENSE` file, `GPL-3.0-or-later` packaging metadata, and standard GNU copyright & warranty disclaimer notices to `--version` and source headers.
- **Dynamic CLI Help Layout Engine**: Implemented `print_help_entry` to dynamically calculate column spacing, wrap long option descriptions to terminal width, and align continuation lines.

### Fixed
- **CLI Help Formatting**: Replaced manual column padding in `advance -h` with dynamic formatting that adapts to terminal width and emoji display settings.

## [0.11.0] — 2026-10-23

### Added
- **Granular Custom Manager Wizard**: Added Quick Setup mode to jump straight to Review & Save with smart defaults, optional step skipping across setup phases, and interactive configuration of advanced engine settings (`PROBE_ACTIVE_CMD` service probe, `EXCLUDE_HOLD_CMD`/`EXCLUDE_UNHOLD_CMD` package holds, and `POST_UPDATE_MSG` post-update notifications) in both the creation wizard and manager edit submenus.

## [0.10.1] — 2026-10-23

### Fixed
- **CLI Help Menu Alignment**: Realigned general option columns in `advance -h` for uniform terminal presentation across short and long flags.

## [0.10.0] — 2026-10-23

### Added
- **Smart Self-Update Detector**: Added an asynchronous, non-blocking background update detector that queries upstream git tracking branches with a 6-hour cache, atomic cache storage, and customizable response behavior via `SELF_UPDATE_CHECK` (`prompt`, `notify`, `auto`, `off`).
- **Interactive Self-Update Prompt**: Added interactive prompt (`[Y/n/a/d]`) when new updates are detected, with one-touch immediate update and transparent re-execution of the original command, version skipping, and automatic mode switching.
- **Self-Update Preferences Hub**: Added dedicated `Self-Update Check` selector in `advance config` (under *Execution & Error Handling*) with live mode previews and real-time FZF selector.
- **Self-Update Command Expansion (`selfupdate`, `-U`)**: Added `selfupdate` alongside `self-update`, along with `-U`, `--self-update`, and `--selfupdate` CLI flags for fast tool suite updates across option parsing, help text, man pages, and documentation.

## [0.9.35] — 2026-10-23

### Added
- **Changelog Short Flag (`-c`)**: Added `-c` short flag for `--changelog` across CLI option parsing, help text, and documentation for quick access to formatted release notes and the interactive FZF browser.
- **Automatic `fzf` Dependency Installation**: Automatically installs `fzf` via active catalog package manager or official git release fallback during `install.sh` and upon launching interactive configuration or scheduling menus.
- **XDG Base Directory Support**: Configuration, data, state, and cache paths now honor `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`, and `XDG_CACHE_HOME` (as well as `ADVANCE_*_DIR` overrides) with automatic one-time migration from legacy paths (`lib/xdg.sh`).
- **Arch Linux Packaging (`PKGBUILD`)**: Added VCS `PKGBUILD`, `.SRCINFO`, and `advance-git.install` for system-wide Arch Linux installation (`makepkg -si`).
- **In-App Changelog Browser & Release Notes**: Added `advance changelog` subcommand, `--changelog` flag, interactive FZF release notes browser in `advance config`, and automatic "What's New" highlights after `advance self-update`.
- **`NO_COLOR` Standard Support**: Automatically disables ANSI color sequences when the `NO_COLOR` environment variable is set.

### Changed
- **Self-Update Output Streamlining**: Suppressed noisy Git advice hints and eliminated redundant full installer runs when the repository is already up to date.
- **FZF Menu & Preview Performance**: Cached catalog drift checks per session, eliminated `sed`/`find`/`grep` subshell lookups during FZF cursor movement via hidden tab-delimited metadata columns, cached static previews in `advance config`, and replaced external process spawns in the catalog and changelog browsers with pure-bash/awk parsing.
- **Catalog Tool Path & Check Fallbacks**: Updated `pnpm`, `pipx`, and `cargo` catalog recipes to respect tool-specific home variables (`PNPM_HOME`, `PIPX_HOME`, `CARGO_HOME`), and added `-Qu` fallback to `pacman`, `paru`, and `yay` when `checkupdates` is not installed.
- **Packaged Install Guard**: `advance self-update` now detects system-wide package installations and advises updating via the system package manager.

### Fixed
- **NPM Global Update Permissions**: The NPM catalog recipe now dynamically tests write permissions on the global node modules root (`npm root -g`) and seamlessly runs with `sudo` when root-owned, eliminating `EACCES` permission denied errors while preserving unprivileged execution for NVM and user prefix environments.
- **Snapshot Backend Auto-Detection & Porcelain Isolation**: Advance now auto-detects whether Checkpoint has an operational snapshot backend configured prior to initiating pre-update snapshots, avoiding futile retries or spurious failure menus on systems without snapshot backends (such as WSL); captured machine-readable porcelain variables in memory to prevent raw IPC strings from leaking to the terminal; and silenced desktop notification errors when the DBus notification service is unavailable.
- **Self-Update Fast-Forward & Remote Alignment**: Enforced `--ff-only` during `advance self-update` and added automatic remote alignment when migrating from single-remote checkouts.
- **Safe `DEFAULTS` Argument Parsing**: Parsed `DEFAULTS` via `read -r -a` to avoid unquoted glob expansion and word-splitting edge cases.
- **Atomic Configuration Writes**: `save_config` now writes to a temporary file and atomically renames it into place with sorted group keys.

## [0.9.34] — 2026-10-21

### Added
- **Interactive Check Updates Configuration Flow**: Added guided presets (Always Run, Output-Based, and Exit-Code detection), timeout customization, and a 15-second live test runner to both the Custom Manager Wizard and Manager Edit menus.
- **Priority Reordering Hotkeys & Badges**: Added direct `Alt+Up` and `Alt+Down` (`Ctrl+Up`/`Ctrl+Down`) keyboard shortcuts in the configuration menu to reorder priority groups and package managers with live cursor tracking, visual execution order badges (`[★ Active Winner]`, `[↳ Standby #N]`, `[#1]`), and automatic conflict-free priority assignment.
- **Companion Self-Update Synchronization**: `advance self-update` now automatically verifies and updates companion tool Checkpoint when installed.
- **Dynamic Service Probing**: Added runtime evaluation of `PROBE_ACTIVE_CMD` in package manager recipes to verify active daemon or service states before scheduling updates.
- **In-App Changelog Browser**: Added `advance changelog` subcommand, `--changelog` flag, and interactive version browser in `advance config`.

### Changed
- **Hardened Self-Update Engine**: Explicitly pulls the current upstream tracking branch and cleanly aborts without installing stale code if network or pull errors occur.
- **Configuration Hub Memory Safety**: Replaced temporary files in configuration previews with in-memory environment buffers, preventing buffer loss on menu cancellation.
- **Documentation & CLI Parity**: Standardized command descriptions, column alignment, troff man page references (`advance.1`), and README usage examples across all platforms.

### Fixed
- **WSL Quoting & Piping**: Resolved bash syntax and pipe evaluation issues when executing automated confirmation wrappers.
- **Parser Trailing Newlines**: Added non-empty line guards to configuration parsers so recipe and settings files without trailing newlines parse reliably.
- **Preview Metadata Lookup**: Implemented fallback metadata lookup by recipe name to eliminate empty previews when display titles differ from filenames.

## [0.9.33] — 2026-10-20

### Added
- **Native Windows Shipping Pipeline**: Added `ship.ps1` with feature parity to `ship.sh` for native pre-flight validation, syntax checks, and dual-remote publishing without WSL overhead.
- **Dynamic Repository Resolution**: Updated repository resolution to locate source directories relative to the executing script.

## [0.9.32] — 2026-10-20

### Added
- **Guided Custom Manager Wizard**: Redesigned custom manager creation into a 5-step guided walkthrough with automatic binary detection, wrapper stripping, and conflict validation.
- **Interactive Flags & Extras Editor**: Added non-destructive configuration editing submenus that preserve untouched values.

## [0.9.29] — 2026-10-20

### Added
- **Multi-Tier Network Connectivity Check**: Implemented default route verification, NetworkManager connectivity checks, DNS resolution via system resolver, and distro HTTP fallbacks.
- **Non-Interactive Manager Declarations**: Added declarative `FLAGS_AUTO_CONFIRM=none` schema to prevent redundant warnings on non-interactive managers.

## [0.9.25] — 2026-10-20

### Changed
- **Headless Environment Guard**: Prevented menu hangs in headless environments by alerting and exiting gracefully.
- **Package Hold Cleanup**: Guaranteed automatic release of temporary package manager holds on interruption or abort signals.

## [0.9.1] — 2026-10-15

### Added
- **Modular Multi-File Architecture**: Decomposed core functionality into modular libraries with lazy-loaded configuration wizards.
- **3-Tier Manager Catalog**: Introduced upstream catalog recipes, active symlink enrollment, and custom drop-in overrides with automatic discovery.
- **Transactional Porcelain IPC**: Added machine-readable communication contracts with Checkpoint for pre- and post-update safety snapshots.
