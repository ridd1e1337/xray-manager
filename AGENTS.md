# Repository Guidelines

## Project Structure & Module Organization

`sb` is the CLI entry point and loads modules from `lib/`. State, rendering, services, certificates, status/logs, and tunnels have separate modules. Protocol renderers live in `protocols/`; installation uses `install.sh`/`setup.sh`; architecture notes are in `docs/`.

The source of truth is `/etc/xray-manager/state.json` plus protected secret and certificate files. Never edit generated `config.json` as persistent state.

## Development Policy

Do not add or restore test scripts, test environments, fixtures, test plans,
or test instructions. Do not provision disposable test hosts or containers.
Keep runtime configuration validation and atomic
candidate-check-install-rollback behavior as production features.

## Coding Style & Naming Conventions

Use Bash with `set -Eeuo pipefail`, two-space indentation, quoted expansions, and `local` variables. Prefer `snake_case` functions and variables; reserve `SBM_*` names for exported configuration paths and runtime settings. Keep protocol logic in `protocols/<name>.sh` and cross-protocol behavior in `lib/`. Use `jq --arg`/`--argjson` to construct JSON instead of string interpolation. Protect mutating operations with `with_lock` and preserve atomic candidate-check-install-rollback behavior.

## Commit & Pull Request Guidelines

Follow the existing Conventional Commit style: `feat:`, `fix:`, or `chore:` followed by an imperative summary. Keep commits scoped and reviewable. Pull requests should explain behavior changes, migration or rollback risk, supported distributions, and commands run. Include terminal output for CLI changes and update `README.md`, `CHANGELOG.md`, `VERSION`, or state documentation when relevant.

For every completed change, increment `VERSION`, synchronize the fallback and current-version documentation, update `CHANGELOG.md`, then commit and push to the GitHub repository. Keep Alpine/BusyBox and OpenRC compatibility alongside Debian/systemd.

## Releases

Pushing to `main` is the rollout: machines update themselves daily. They run a download only if `RELEASE.sha256` / `RELEASE.sig` match the key pinned in `install.sh` and the version is not older than theirs. After raising `VERSION`: `git add -A && ./sign-release.sh`, commit, `./sign-release.sh --check`, push. The private key is `/root/.config/manager-release/signing-key.pem` on the controller only, the same for both managers; without it no machine accepts an update, so a new key must be pinned by a release still signed with the old one. Files with `export-ignore` in `.gitattributes` are not part of a release.

## Security & Configuration Tips

Treat backups, exports, API tokens, node credentials, and private keys as secrets. Never commit generated configs or runtime data. Verify downloaded artifacts and retain least-privilege service settings. Ordinary installation and node operations must not automatically alter host firewalls. Explicit VPS initialization (`xm vps init` or installer `--init-vps`) installs Caddy/UFW/Fail2ban and opens 22/TCP, 80/TCP, 443/TCP and 443/UDP while preserving the current SSH port and existing rules.

## Guests

`xm guest` (`lib/guest.sh`, shared; `lib/guest_engine.sh`, per core) is what the panel's 「分享」 page gives each friend credentials of their own with; the rules are in sb-manager's `AGENTS.md`. Here a guest's traffic is the running totals of its users `NODE:guest-ID` in the user ledger (`lib/user_limits.sh`) plus what Xray's Stats API has counted since the last collection; `guest_epoch` in that ledger tells the panel when the totals started again.

## Files Shared With sb-manager

The modules listed in `shared-files.txt` of the sbmanager repository (their second line says so) are generated copies: never edit them here. Change the file in `../sbmanager` and run `./sync-shared.sh` there; it rewrites this repository's copy with the product names replaced. `./sync-shared.sh --check` in sbmanager must report no difference before committing here. Everything else in this repository is edited here as usual; `lib/common.sh` sets `SBM_CORE_LABEL`, `SBM_CORE_BIN`, `SBM_CORE_LOG` and `SBM_CORE_ERROR_LOG`, which the shared modules use to refer to Xray.

A module that is only partly independent of the core is split in two: `lib/X.sh` (a generated copy) holds the functions shared with sb-manager and loads `lib/X_engine.sh`, which belongs to this repository and holds the Xray-specific functions: edit that one here. A function that both managers could use as it is belongs in `X.sh`, in the sbmanager repository. The version fallback is in `lib/common_engine.sh`. `schemas/panel-shared.json` is a generated copy too; `schemas/panel.json` refers to its sections as `{"shared": "PAGE/TITLE"}`.

## Panel Form Schema

`xm node schema` prints `schemas/node-form.json` (version 3); the web panel builds its "add node" form from it, laid out like 3x-ui's "add inbound" dialog. Whenever a `node add` flag, protocol, or allowed value changes, update that file in the same commit. Each field has a `group` (`basic`, `client`, `proto`, `transport`, `security`, `sniffing`, `advanced`), a `kind` (`text`, `number`, `select`, `radio`, `tags`, `switch`), and one of: a `flag`; a `set` list of `[target, path, fixed-value?]` entries that the panel writes into the inbound / outbound extension JSON; or a `post` command (`cmd` with `{id}`, `flag`, optional `suffix`) that runs after the node is created. A `set` field needs the top-level `json_flags` (which flag carries the inbound / outbound extension) and `ext_from` (where it lives in a stored node); its `type` is `int` or `list`, `join` turns a `tags` choice into one string, kind `pairs` writes an object (name → value) and kind `rows` an array of objects described by `columns` (`key`, `label`, optional `options`, `type` `int`/`auto`, `required`). Kind `blocks` writes an array of `{type, settings}`: each card picks one of `variants` (`value`, `label`, `fields`), whose fields are ordinary field descriptions keyed by their path inside `settings` (`wrap` puts a rows value inside one more array). Two fields must never `set` the same path: when editing, a hidden field removes its path. A field that other fields' `when` depends on must have a working `from`, or those fields are hidden — and so cleared — on every edit. `when_any` is a list of `when` groups of which one must hold. Top-level `patch_flags` names the flags that take `{set, unset}` patches of the extension (the panel then edits with those instead of sending the whole extension), `check.prefix` the options that turn `node add` into a validation-only run, and a protocol's `presets` (`label`, `note`, `values`) are starting points offered above the form. `when` shows a field only for the listed values of another field, `when_filled` only once another field has a value; `hidden_emit` is the flag value sent while the field is hidden. `value` prefills a field, `generate` (`uuid`, `hex:N`, `password:N`) and `random` (`[min, max]`) add a regenerate button and with `auto` start filled, `invert` sends a switch's flag when it is off, `readonly` rows only inform. For editing an existing node the top-level `edit.cmd` is the change command, a field's `from` is the path (or list of paths) of its current value in the node's JSON (`from_map` translates stored values, `from_match` is a list of `[regex, value]` pairs where the first match wins, `edit_empty` is what clearing the field sends), `edit: "no"` marks a field that cannot be changed afterwards and `create_only` one that only exists at creation; each protocol's `state` is its name in the stored node. A protocol's `fields` entry may be an object (`{"key": …}` plus overrides). Never add a field that asks the operator to type JSON (`kind: json`): raw fragments are a CLI-only feature.

## Panel Feature Pages

`fixes` (in `schemas/panel-shared.json`) maps a health issue code, without its `:subject`, to what the panel offers for it: `label`, `args`, `note`, an optional read-only `preview` command, or just the `page` to open. When you add a health issue that a command can solve, add its fix in the same commit; `args` must run without questions and must not interrupt other programs on the host. `choose` replaces the preview with a list of ports to tick: `cmd` prints the list as JSON, `args` gets the ticked ports as `{ports}`, then `confirm` or `undo`.

`xm panel schema` prints `schemas/panel.json`: the pages, status lines, tables and actions the web panel shows besides the node form. Each action is a command template (`args` with `{field}`, `{row.key}` and optional `{field?}` placeholders) plus `fields` (the same kinds as the node form; a field with a `flag` is appended as an option). When a command, flag or JSON output changes, update this file in the same commit. A status item or column may carry a `map` (stored word → wording shown), a field `secret: true` (typed hidden, masked in the command shown), and a `source` (options read from a command's JSON, optionally with `filter`); `kind: tags` with a `source` lets the operator click several. Only offer commands that work without a terminal (no prompts) and never ask for JSON input. A section's `note` is one short line; anything longer goes in its `help`, which the panel shows only on demand. The panel turns an 开启 / 关闭 pair of actions beside a yes/no status item (matched through the item's `labels`) into one switch, keeps at most three actions as buttons and puts read-only views (`show`), dangerous actions and the rest into a ⋯ menu; an action's `menu` (`true` / `false`) overrides where it goes. Mark only the one action a card is for as `primary`.
