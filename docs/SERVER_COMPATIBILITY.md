# Server Compatibility and Safe Deployment

This fork is being adapted for the existing BM/GenieACS host. This document is the deployment baseline; it does not mean the integration has already been installed or tested on the server.

## Confirmed server baseline

| Component | Existing server |
|---|---|
| OS | Ubuntu 24.04.5 LTS (noble) |
| Node.js | v24.22.3 |
| npm | 11.19.1 |
| GenieACS | 1.2.16 (build 26032938e9) |
| MongoDB server | 8.0.38 |
| MongoDB Node driver (resolved from GenieACS) | 4.17.2 |
| GenieACS global install | /usr/lib/node_modules/genieacs |
| GenieACS environment | /opt/genieacs/genieacs.env |
| Extensions | /opt/genieacs/ext |
| Logs | /var/log/genieacs |
| CWMP | 10.5.5.3:7547 |
| FS | 10.5.5.3:7567 |
| NBI | 127.0.0.1:7557 |
| UI | 127.0.0.1:3000 |

Existing systemd services: genieacs-cwmp, genieacs-nbi, genieacs-fs, genieacs-ui, and mongod. Preserve their current configuration and service users unless a reviewed migration explicitly requires a change.

## Non-negotiable compatibility rules

1. Work on branch `server-compat`. Do not commit compatibility work to `main`, and do not merge it automatically.
2. Do not run `install.sh --fresh` / `install.sh -f` on this host.
3. Do not downgrade or replace Node.js 24 with Node.js 20 automatically.
4. Do not reinstall MongoDB, replace its configuration, rotate credentials, or run destructive restore commands.
5. Never run `mongorestore --drop`, drop collections, or drop the GenieACS database.
6. Do not overwrite `/opt/genieacs/genieacs.env`; do not print, request, or commit its contents.
7. Do not patch the installed GenieACS UI binary until the exact 1.2.16 source anchor and backup have been verified on the host.
8. Do not restart or stop production services as part of repository preparation.
9. Any database seed must be reviewed for existing document IDs and must preserve unrelated documents. Existing matching IDs must not be overwritten silently.
10. Do not expose Telegram/Gemini tokens, Wi-Fi credentials, WhatsApp session keys, or other secrets in API responses, logs, Git, or screenshots.

## Repository compatibility work

The upstream installer targets older defaults (including Node.js 20 and GenieACS 1.2.13). Those defaults are not the server baseline. The compatibility branch must separate:
- a fresh-install path for a new host; and
- a non-destructive integration path for this already-running GenieACS 1.2.16 host.

The existing upgrade installer is not approved for production use until its file replacements, package installation, UI patch, database seed, service account, and restart behavior have been made explicit and reviewed.

## Required checks before enabling integration

- Confirm the installed MongoDB server version and the MongoDB Node driver version used by GenieACS. Do not expose connection strings or credentials.
- Inspect the exact router insertion anchor in `/usr/lib/node_modules/genieacs/bin/genieacs-ui` and compare it with the patcher's expected anchor.
- Verify the API router against the Koa/router versions used by GenieACS 1.2.16. Keep `koa-router` in the isolated `/opt/genieacs-agent/ui-deps` directory and expose it to `genieacs-ui` through its dedicated `NODE_PATH`; do not run npm install inside GenieACS global `node_modules`.
- Audit every API route for authentication, authorization, input validation, rate limits, and secret redaction. In particular, protect ODP CRUD, bot configuration, Wi-Fi/OTP, voice, and update endpoints.
- Remove or disable any updater that performs `git reset --hard origin/main` or runs an installer automatically. Updates must target an explicitly reviewed commit on the compatibility branch.
- Run static checks and tests against a staging copy or isolated test database before production.
- Back up the GenieACS database and relevant configuration before any production migration. Keep backups outside the repository and protect their permissions. Test archive restoration only into an isolated MongoDB database/instance; never restore over production as a rollback shortcut.

## Read-only checks after updating the local clone

Run these checks before any installer command:

```bash
git pull --ff-only origin server-compat
bash -n install.sh
bash -n scripts/preflight-server.sh
node --check files/patch-ui.js
node --check files/seed-mongo.js
node --check files/integrated-api.js
node --check files/whatsapp/whatsapp-bot.mjs
node --check files/whatsapp/waLidStore.mjs
sudo bash scripts/preflight-server.sh
```

Confirm the preflight reports the exact UI anchor and reports both `mongodump` and `mongorestore` versions. Never run `install.sh --upgrade` until the database backup prerequisite, manifest, and file/service rollback procedure have been reviewed and tested.

## Rollout sequence

1. Review and adapt code on `server-compat`.
2. Run repository checks and review the complete diff.
3. Verify server-specific compatibility checks without changing production state.
4. Prepare a private database/file backup, verify the manifest, and test file/service rollback plus MongoDB archive restoration on isolated test data.
5. Deploy only the reviewed integration files, with a dry-run/manifest and explicit confirmation before service restarts or database writes.
6. Verify CWMP, NBI, FS, UI, device inform/provisioning, and each added feature independently.
7. Keep `main` unchanged until the user explicitly approves a merge.

## Changes prepared on server-compat

- Added `scripts/preflight-server.sh`, a read-only check for OS, Node/npm, GenieACS version, MongoDB server/driver, services, listening ports, and the exact UI patch anchor. It never reads or prints the GenieACS environment file.
- Made the UI patcher strict for GenieACS 1.2.16, exact single-anchor only, backup-first, atomic, and dry-run by default. It no longer uses the fallback insertion point.
- Changed MongoDB seeding to insert missing documents only. Existing VirtualParameters, Presets, Provisions, and UI config documents are not overwritten.
- Removed the hardcoded `genie:genie` MongoDB fallback and stopped passing the MongoDB URI as a process argument.
- Added GenieACS UI-session and role-permission checks to map/ODP read-write endpoints, bot configuration, WhatsApp administration, voice-assistant commands, and logo uploads. Checks use the native `ctx.state.authorizer.hasAccess(resource, level)` permission model (read level 2, write level 3). Because these custom routes query MongoDB directly rather than using GenieACS row-filter/field-validator helpers, they additionally require full administrator rights (`users` level 3 and `permissions` level 3).
- Redacted Telegram and Gemini credentials from bot-config GET responses. Empty secret fields no longer erase stored values.
- Added a private bearer token for the WhatsApp-to-agent API. The installer stores it in `/opt/genieacs-agent/whatsapp.env` (mode 0600) and loads that file only into `genieacs-ui` via a systemd drop-in and the WhatsApp worker. CWMP, NBI, and FS do not inherit this token.
- Added the missing `waLidStore.mjs` module required by the WhatsApp worker and ensured the installer copies it.
- Changed the WhatsApp systemd worker from root to the unprivileged `genieacs` account with restricted filesystem access. Removed the upstream hardcoded administrator phone number; the admin list must be configured by the operator.
- Hardened Wi-Fi portal OTP verification with cryptographic code generation, a five-attempt limit, and TTL indexes matching the actual session/OTP expiry fields.
- Changed MyWiFi customer sessions to HttpOnly, SameSite=Strict cookies; removed token exposure through localStorage, custom JavaScript headers, and URL query parameters.
- Disabled the legacy web updater endpoints that fetched/reset `origin/main` and ran the installer automatically.
- The installer on `server-compat` now disables `--fresh` entirely, performs a strict version/anchor preflight, rejects symlinked destination files/directories, requires both `mongodump` and `mongorestore`, and creates a private MongoDB archive. It validates the archive with `mongorestore --dryRun` before replacing integration files; the temporary credential config is mode 0600 and removed after validation. The manifest records present/absent files (including the UI patch backup/temp sidecars, existing WhatsApp `node_modules`, and isolated UI `ui-deps`), prior service state, and ownership/mode of the two parent directories changed by installation. A cleanup trap removes the temporary MongoDB credential config on normal exit and handled errors/signals. Once the first production write begins, an error or handled interrupt invokes the rollback script non-interactively from that private backup; database changes are not reversed automatically. If dump or archive validation fails, the installer stops before modifying production files.
- Added `scripts/rollback-upgrade.sh`, which requires an explicit backup directory and typed confirmation for manual use (the installer can pass an internal confirmation after a failure), restricts GenieACS restore paths to known install roots, validates the entire file and directory metadata manifests (including rejecting duplicate manifest keys) before changing files, restores only allowlisted files/configuration/dependency directories, restores prior ownership/mode for the agent and UI drop-in parent directories, and restores service activity plus enabled/disabled/masked WhatsApp states. If a directory did not exist before but now contains new data (for example, a WhatsApp session), rollback preserves that data and warns instead of deleting it. It deliberately does not restore or delete MongoDB data automatically.
- Added `scripts/test-rollback-isolated.sh`, which exercises file restoration/removal, preservation of newly generated data, directory metadata, simulated service-state actions, symlink rejection, and duplicate-manifest rejection inside a disposable filesystem sandbox. The test does not touch host services or production paths.
- Added `scripts/test-installer-failure-isolated.sh`, an end-to-end installer test. It redirects all production absolute paths into a disposable tree and stubs systemctl, MongoDB tools, npm, and ownership commands. It injects failures at two stages: the first isolated UI dependency install (after UI files are patched) and WhatsApp service restart (after worker/config/service files have been written). Both scenarios assert that original GenieACS files/configuration are restored, newly created paths are removed, prior service activity is requested, temporary MongoDB credential configs are deleted, and the test URI is not printed. It then runs one fully stubbed successful upgrade and verifies expected integration files, systemd calls, and that the agent token remains isolated from `genieacs.env`. It never connects to MongoDB or systemd on the host; npm and seed-mongo are stubbed, so this is a transaction-flow test, not dependency installation or live database validation.
- Added `scripts/test-mongodb-archive.sh`, which starts a disposable MongoDB 8.0 container, creates a gzip archive using the installer's `mongodump --config` pattern, validates it with `mongorestore --dryRun`, restores it into a separate test database without `--drop`, and verifies restored document contents plus preservation of unrelated data.
- Removed unauthenticated localhost MongoDB URI fallbacks from both the seeder and integrated API. Database access requires the configured connection URI from the environment.
- The installer now changes ownership/permissions only on the seven copied frontend files, not every file in GenieACS `public/`. The `koa-router` dependency is installed separately under `/opt/genieacs-agent/ui-deps`, and the UI systemd drop-in sets `NODE_PATH` for that isolated dependency tree; the GenieACS global `node_modules` is not modified. The installer also assigns the WhatsApp worker source files to the unprivileged `genieacs` account.
- Removed automatic stopping of a legacy agent service and removed the global Git safe-directory wildcard / automatic repository copy.

## Current status

- Compatibility branch created from `main`; `main` remains unchanged.
- Repository changes are prepared but have not been installed on the server.
- Latest GitHub Actions run before the installer hardening passed: Node.js 24 shell/JavaScript checks, Baileys import smoke test, rollback integration tests, MongoDB 8.0 archive round-trip, and the GenieACS 1.2.16 UI patcher fixture. Run: https://github.com/unkl933/genieacs-multitab/actions/runs/48071075503.
- Installer hardening commit chain on `server-compat`: `df3229a` (transaction/error handling and destination symlink guards), `96f0423` (non-interactive rollback and masked service restoration), `7ffd227` (signal cleanup and UI patch temp sidecar backup), `9c36b8e` (CI assertions), and `7312225` (runtime-masked and transitional systemd states). The isolated installer suite now passes two injected failure points plus one stubbed successful upgrade. Latest passing run: https://github.com/unkl933/genieacs-multitab/actions/runs/48075838424 (commit `ac8eb1f`). This does not exercise real npm installation, a live MongoDB connection, real systemd services, or power loss/SIGKILL; it is not a live production upgrade.
- The read-only preflight must be run on the actual host before deployment.
- The exact GenieACS 1.2.16 UI anchor and MongoDB driver/server versions are verified from the host. GenieACS 1.2.16 source confirms `ctx.state.user`, `ctx.state.authorizer`, and `authorizer.hasAccess(resource, level)` are populated by the UI middleware.
- The production host's read-only preflight confirmed both `mongodump` and `mongorestore` 100.20.1 are installed.
- Node.js 24 compatibility of Baileys and the full UI/API integration still needs runtime testing.
- The MongoDB archive creation path has been exercised end-to-end against a disposable MongoDB 8.0 instance in CI, including a real restore into a separate test database. The production backup path has not been run against the production database. File/service rollback has passed its disposable filesystem integration tests; production rollback remains unexecuted.
- Do not deploy until the preflight output, complete diff, and rollback test have been reviewed. No production compatibility claim is made yet.
