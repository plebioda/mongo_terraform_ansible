# SEP + OpenManager images

Images needed to run PMM + SEP + OpenManager + bare PMM clients through this
project (Docker target). All public; no registry login required.

| Component | Image | Where it goes |
|---|---|---|
| PMM Server | `perconalab/pmm-server-fb:PR-4571-a08488b` | PMM Monitoring Server → PMM Server Image → "Custom image…" |
| SEP side-car | `ghcr.io/plebioda/sep:PMM-15347-om-integration-v2` | Auto-filled when "Deploy SEP + OpenManager side-car" is checked |
| Bare PMM client (Ubuntu) | `ghcr.io/plebioda/pmm-client-node:3` | Bare PMM Clients → Image dropdown → Ubuntu |
| Bare PMM client (Rocky) | `ghcr.io/plebioda/pmm-client-node-rocky:3` | Bare PMM Clients → Image dropdown → Rocky Linux |

Everything else (MongoDB nodes, MinIO, LDAP, watchtower, Grafana renderer)
can stay on this project's own defaults.

## Why the PMM Server image must be this one

SEP/OpenManager support (`PMM_ENABLE_SEP`, `PMM_ENABLE_NOMAD`, the `/sep`
nginx proxy, the Postgres exposure for SEP's database) is not in any
released PMM build - it only exists on unmerged feature branches (PMM PRs
#5653/#5700 for the SEP integration, plus PMM-15347's om_bootstrap work).
This feature-build tag is a snapshot of those branches, built as a real
image. The project's own default (`percona/pmm-server:latest`) does not
understand `PMM_ENABLE_SEP` at all - SEP would start with no database and no
proxy, and OpenManager would never become available.

## Why the bare-client images are custom

`om_bootstrap` needs a host it can run `systemctl`/`apt`/`dnf` against
directly. The official `percona/pmm-client` image has no init system and
cannot satisfy that. These two images are built from this workspace's
`psmdb/Dockerfile` with real systemd as PID 1 - `WITH_PSMDB=0` (no mongod)
and `BASE_OS=ubuntu` / `BASE_OS=rocky`.

You can point a bare client at any other image that satisfies the same
constraint by picking "Custom image…" in the wizard and pasting the link.
