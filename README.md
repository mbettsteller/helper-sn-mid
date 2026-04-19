# helper-sn-mid

## Disclaimer

This project is an independent, open-source tool and is not affiliated with, endorsed by,
sponsored by, or connected to ServiceNow or its affiliates. 'ServiceNow' is a registered
trademark of ServiceNow, Inc.

## What this is

A reusable Docker build for a **ServiceNow MID Server**, built locally
from the official ServiceNow Linux Docker Recipe. Drop it next to any
project that needs a MID Server — there's no dependency on any
particular consumer.

Because the image is built from the recipe downloaded from **your**
ServiceNow instance, it is pinned to that instance's exact release and
build. First boot lands on-version, so the MID does not enter an
auto-upgrade cycle.

## What you get

- Multi-stage Dockerfile (AlmaLinux 9 base, non-root `mid` user).
- Official ServiceNow init script (`asset/init`) — uses `xmlstarlet`
  for `config.xml` edits, so **arbitrary passwords work**, including
  those with XML metacharacters (`<`, `>`, `&`, quotes).
- Built-in `HEALTHCHECK` based on MID heartbeat (every 5 min; 3 misses
  = unhealthy).
- `docker-compose.yml` with env-var-driven configuration.
- `refresh-recipe.sh` helper for upgrading to a newer instance build.

## Requirements

- Docker (Engine 20.10+ or Docker Desktop with the Compose plugin).
- Network egress to `install.service-now.com` at build time (to fetch
  the MID installer zip baked into the recipe's Dockerfile).
- A ServiceNow instance you have admin access to, so you can:
  1. Create a user with the `mid_server` role (don't use `admin`).
  2. Download the Linux Docker Recipe (needed once, to seed this
      folder — see [Updating the pinned release](#updating-the-pinned-release)
      for how to refresh).

## Setup

```bash
cp .env.example .env
# fill in the four required values
docker compose up -d --build
```

The first `--build` takes ~2–5 minutes: it pulls `almalinux:9.2` and
`eclipse-temurin:8-jdk-alpine`, downloads ~500 MB of `mid.zip` from
`install.service-now.com`, and assembles the final image
(~1 GB uncompressed). Subsequent `docker compose up -d` reuses the
cached image.

Watch the MID register and connect:

```bash
docker compose logs -f mid-server
```

The MID goes green when you see `MID Server started` followed by
`Successfully connected to instance:` with your instance name.

## Environment variables

| Var                      | Required | Purpose                                                        |
|--------------------------|----------|----------------------------------------------------------------|
| `MID_INSTANCE_URL`       | yes      | Full URL, e.g. `https://devNNNNNN.service-now.com`             |
| `MID_INSTANCE_USERNAME`  | yes      | MID-role user on the instance                                  |
| `MID_INSTANCE_PASSWORD`  | yes      | Its password                                                   |
| `MID_SERVER_NAME`        | no       | `ecc_agent` record name; default `helper-sn-mid-native`        |

Optional extras supported by the recipe (not wired into the default
compose; add to `docker-compose.yml` if needed):

| Var                                         | Purpose                                         |
|---------------------------------------------|-------------------------------------------------|
| `MID_PROXY_HOST` / `MID_PROXY_PORT`         | HTTP(S) proxy to reach the instance             |
| `MID_PROXY_USERNAME` / `MID_PROXY_PASSWORD` | Proxy auth                                      |
| `MID_MUTUAL_AUTH_PEM_FILE`                  | Path inside container for mutual-TLS cert       |
| `MID_SECRETS_FILE`                          | Path inside container for file-based secrets    |
| `MID_SSL_BOOTSTRAP_CERT_REVOCATION_CHECK`   | Toggle OCSP check on bootstrap cert             |
| `MID_SSL_USE_INSTANCE_SECURITY_POLICY`      | Use the instance's SSL policy                   |

## Validate the MID Server on the instance

A freshly-registered MID lands in the `ecc_agent` table with
`validated=false`. Until an admin validates it, the instance will not
dispatch work. Either:

- **UI**: MID Server → Servers → open the record → click **Validate**.
- **REST**:

  ```bash
  curl -u admin:PASSWORD -X PATCH \
    -H 'Content-Type: application/json' \
    -d '{"validated":"true"}' \
    "$MID_INSTANCE_URL/api/now/table/ecc_agent/SYS_ID"
  ```

## Updating the pinned release

When ServiceNow patches the instance (or you originally set this up
against a different instance), refresh the recipe:

```bash
./refresh-recipe.sh https://devNNNNNN.service-now.com admin PASSWORD
docker compose build --no-cache
docker compose up -d
```

The helper fetches the instance's `mid_server_download_ui.do` page
(same source as the UI's **Copy download link** button under *Linux
Docker Recipe*), extracts `Dockerfile` + `asset/` in place, and leaves
the rest of the repo untouched. Review the diff before rebuilding:

```bash
git diff Dockerfile asset/
```

## Reset / re-register

MID state lives inside the container (no bind mount by design —
the MID's encryption keypair shouldn't be recoverable by another host).
To wipe and re-register:

```bash
docker compose down
docker compose up -d --build
```

**Important**: recreating the container generates a fresh encryption
keypair. The previous MID's public key is still stored in the
instance's `ecc_agent` record, so the new container will log:

```bash
MID Server encryption keys do not match and are no longer valid.
To restore proper functionality, invalidate and re-validate the MID Server.
```

A soft invalidate + revalidate via REST does **not** always clear the
stored key. The reliable fix is to delete the stale `ecc_agent` record
entirely before starting the new container:

```bash
curl -u admin:PASSWORD -X DELETE \
  "$MID_INSTANCE_URL/api/now/table/ecc_agent/SYS_ID"
```

The new container then registers as a new record with its own keys.
Alternative: change `MID_SERVER_NAME` in `.env` so the new container
registers under a different record.

## Signature verification

The Dockerfile's pre-install stage supports verifying the digital
signature of `mid.zip` against ServiceNow's signing CA. The compose
passes `MID_SIGNATURE_VERIFICATION=FALSE` because the Alpine base in
the build stage doesn't carry the ServiceNow CAs (verification fails
before any certs can be added). The zip is fetched from
`install.service-now.com` over TLS, so transport integrity is
preserved. To re-enable verification, add the ServiceNow signing CA
chain into the build context and drop the `FALSE` override in
`docker-compose.yml`.

## Files in this folder

| Path                 | Origin                  | Purpose                                            |
|----------------------|-------------------------|----------------------------------------------------|
| `Dockerfile`         | ServiceNow recipe       | Multi-stage build (pre-install + final AlmaLinux). |
| `asset/`             | ServiceNow recipe       | Init scripts used at container start.              |
| `docker-compose.yml` | this repo               | Build + runtime wiring; env-var interface.         |
| `.env.example`       | this repo               | Template for the four required env vars.           |
| `refresh-recipe.sh`  | this repo               | One-shot helper to fetch a newer recipe.           |
