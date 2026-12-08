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

## Current status

- Compatibility branch created from `main`.
- Server baseline recorded from the user's confirmed environment.
- No server files, services, database, or environment variables have been changed by this repository preparation.
- Production compatibility is not yet certified; the UI patch anchor, MongoDB versions, API security, and Node.js 24 behavior still require verification.
