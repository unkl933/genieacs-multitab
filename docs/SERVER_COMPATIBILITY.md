# Server Compatibility and Safe Deployment

This fork is being adapted for the existing BM/GenieACS host. This document is the deployment baseline; it does not mean the integration has already been installed or tested on the server.

## Confirmed server baseline

| Component | Existing server |
|---|---|
| OS | Ubuntu 24.04.5 LTS (noble) |
| Node.js | v24.22.3 |
| npm | 11.19.1 |
| GenieACS | 1.2.16 (build 26032938e9) |
| MongoDB | Already installed and running; exact server/driver versions must be checked before rollout |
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
- Verify the API router against the Koa/router versions bundled with GenieACS 1.2.16. Avoid modifying GenieACS global package metadata merely to satisfy an integration.
- Audit every API route for authentication, authorization, input validation, rate limits, and secret redaction. In particular, protect ODP CRUD, bot configuration, Wi-Fi/OTP, voice, and update endpoints.
- Remove or disable any updater that performs `git reset --hard origin/main` or runs an installer automatically. Updates must target an explicitly reviewed commit on the compatibility branch.
- Run static checks and tests against a staging copy or isolated test database before production.
- Back up the GenieACS database and relevant configuration using a verified restore procedure before any production migration. Keep backups outside the repository and protect their permissions.

## Rollout sequence

1. Review and adapt code on `server-compat`.
2. Run repository checks and review the complete diff.
3. Verify server-specific compatibility checks without changing production state.
4. Prepare a tested backup and a documented rollback procedure.
5. Deploy only the reviewed integration files, with a dry-run/manifest and explicit confirmation before service restarts or database writes.
6. Verify CWMP, NBI, FS, UI, device inform/provisioning, and each added feature independently.
7. Keep `main` unchanged until the user explicitly approves a merge.

## Changes prepared on server-compat

- Added `scripts/preflight-server.sh`, a read-only check for OS, Node/npm, GenieACS version, MongoDB server/driver, services, listening ports, and the exact UI patch anchor. It never reads or prints the GenieACS environment file.
- Made the UI patcher strict for GenieACS 1.2.16, exact single-anchor only, backup-first, atomic, and dry-run by default. It no longer uses the fallback insertion point.
- Changed MongoDB seeding to insert missing documents only. Existing VirtualParameters, Presets, Provisions, and UI config documents are not overwritten.
- Removed the hardcoded `genie:genie` MongoDB fallback and stopped passing the MongoDB URI as a process argument.
- Added GenieACS UI-session checks to administrative map, bot configuration, WhatsApp, and logo endpoints. Voice assistant commands now require an authenticated UI session.
- Redacted Telegram and Gemini credentials from bot-config GET responses. Empty secret fields no longer erase stored values.
- Added a private bearer token for the WhatsApp-to-agent API. The installer generates it in the protected GenieACS environment file without printing it.
- Added the missing `waLidStore.mjs` module required by the WhatsApp worker and ensured the installer copies it.
- Changed the WhatsApp systemd worker from root to the unprivileged `genieacs` account with restricted filesystem access. Removed the upstream hardcoded administrator phone number; the admin list must be configured by the operator.
- Hardened Wi-Fi portal OTP verification with cryptographic code generation, a five-attempt limit, and TTL indexes matching the actual session/OTP expiry fields.
- Disabled the legacy web updater endpoints that fetched/reset `origin/main` and ran the installer automatically.
- The installer now refuses fresh install on an existing GenieACS host, performs a strict version/anchor preflight before copying integration files, and creates a private backup before replacing files.
- Removed automatic stopping of a legacy agent service and removed the global Git safe-directory wildcard / automatic repository copy.

## Current status

- Compatibility branch created from `main`; `main` remains unchanged.
- Repository changes are prepared but have not been installed on the server.
- GitHub Actions passed on Node.js 24: shell syntax checks, JavaScript syntax checks, npm dependency installation, and Baileys import smoke test.
- The read-only preflight must be run on the actual host before deployment.
- The exact GenieACS 1.2.16 UI anchor, MongoDB driver/server versions, and whether the running GenieACS Koa context populates `ctx.state.user.username` still need verification.
- Node.js 24 compatibility of Baileys and the full UI/API integration still needs runtime testing.
- Do not deploy until the preflight output and complete diff have been reviewed. No production compatibility claim is made yet.
