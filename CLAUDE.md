# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repository is

A Docker Compose demo of Posit Team (Connect, two Workbench servers, Package Manager) where each product's built-in Chronicle agent sends to one separate Chronicle server, which stores data in a SeaweedFS bucket standing in for S3. A second, legacy setup in `legacy-v1/` runs the separately installed V1 Chronicle server and agent, and rehearses moving off them step by step. [README.md](README.md), [no-server/README.md](no-server/README.md), and [legacy-v1/README.md](legacy-v1/README.md) are the user-facing documentation, and they record which product and Chronicle versions each setting was tested on. They link to the [Chronicle docs](https://docs.posit.co/chronicle/) and the [chronicle.reports README](https://github.com/posit-dev/chronicle-reports) for anything those already cover, rather than repeating it.

There is no build and no test suite, only the lint and file checks in CI. The scripts are POSIX sh, run as `sh scripts/<name>.sh`, and need only Docker with Compose 2.24 or later. Starting either setup needs the license files in `licenses/` (see [licenses/README.md](licenses/README.md)).

## Commands

### Lint

```sh
shellcheck -s sh -x scripts/*.sh legacy-v1/scripts/*.sh
```

`-s sh` is needed because `scripts/lib.sh` has no shebang, so plain `shellcheck` fails with SC2148. `-x` follows the `. lib.sh` sources.

The GitHub Actions workflow in `.github/workflows/check.yml` runs this lint on every push to `main` and every pull request. It also runs `docker compose config` on the main and legacy Compose files and checks the JSON in `config/s3/`. It starts no containers, because that needs the product licenses.

### Main setup

- `sh scripts/start.sh` always starts clean, running `stop.sh` to remove containers and volumes from any earlier run of either setup. The first start pulls images and takes several minutes.
- `sh scripts/start.sh --no-server` starts the main setup without the separate Chronicle server. Each product's built-in Chronicle runs its own server and stores data in the bucket. It leaves `.state/no-server`, so the other scripts layer the same overlay until a plain `start.sh` removes it.
- `sh scripts/stop.sh` stops both setups and removes their volumes. It keeps the report's R package library, which `compose.yaml` marks external and `run-report.sh` creates.
- `sh scripts/compose.sh <args>` runs `docker compose` with the project name and `.env` the other scripts use, for example `sh scripts/compose.sh restart workbench-a` or `sh scripts/compose.sh logs chronicle-server`.

### Checks against a running setup

These are the closest thing to tests. Each exits non-zero on failure.

- `sh scripts/check-data.sh` passes once data from all products, both Workbench servers and all three `Environment` values has reached the bucket.
- `sh scripts/check-data.sh --host <name> --env <value> --metric <prefix>` checks one host, for example `--host workbench-b --env dept-b --metric pwb_`.
- `sh scripts/check-server.sh` runs `chronicle status` in the server, or in every product without a separate server.
- `sh scripts/check-s3.sh` checks the store supports conditional writes, lifecycle rules and the read-only report identity.
- `sh scripts/refine.sh [YYYY-MM-DD]` forces the server to aggregate and curate a day now, instead of about 30 hours after the day starts (UTC). Without a separate server it runs in every product, because each server compacts only its own data, and the last run (Connect) aggregates all of it.
- `sh scripts/publish-reports.sh` publishes the chronicle.reports usage, Connect, and Workbench dashboards to the demo's Connect and prints their URLs. Connect installs their R packages from the demo's Package Manager.
- `sh scripts/run-report.sh` writes `reports/chronicle-usage.json`. `sh scripts/check-report.sh [--sessions]` runs it and checks the curated data has both departments.
- `sh scripts/aws.sh <aws args>` runs the AWS CLI against the local store, as the server's identity or, with `--as reports`, the read-only one.

### Legacy setup

- `sh legacy-v1/scripts/start.sh` starts the V1 setup.
- `sh legacy-v1/scripts/check-v1.sh [--host <name>]` prints the V1 server's status, or checks one host sent to V1 in the last 3 minutes.
- `sh legacy-v1/scripts/migrate-step.sh <step>` runs one migration step: `inventory`, `v2-server`, `connect`, `workbench-a`, `workbench-b`, `package-manager`, `check`, `retire-v1`, or `restart <service>`. The steps run in that order, and each one is safe to rerun.

## Architecture

### Script conventions

Every script sets `repo_root` from its own path, then sources `scripts/lib.sh`. `lib.sh`:

- loads `.env`, keeping any value already set in the environment, as Docker Compose does, so `WORKBENCH_VERSION=2026.10.1 sh scripts/start.sh` overrides one run
- defaults `COMPOSE_FILE` to `compose.yaml`
- defines `compose()`, which runs `docker compose -p chronicle-example` with `PRODUCT_ARCH` set for the product images
- has the license check and `check_connect_config`, which stops `start.sh` when `CONNECT_VERSION` is before 2026.11 and Connect's `chronicle-local.gcfg` still has `[Server] Enabled = false`

`stop.sh` handles both setups because `all_compose_files` returns every compose file that exists. It leaves out the no-server overlay, which only removes the server from the main setup.

`chronicle_servers` lists the services that run a Chronicle server for the current layout, and `chronicle_cli <service> <subcommand>` runs a `chronicle` subcommand in one of them, with that product's binary, user, and generated config.

Scripts start with a header comment that describes their usage and use `set -eu`. The check scripts and `migrate-step.sh` print `FAIL: ...` to stderr when a check fails.

### Product configuration

`.env` is tracked and sets every version. The README Versions table repeats the main setup and supporting versions. The chronicle.reports version is also in the interactive example in the README, and is the default in `scripts/usage-report.R`, which runs without `.env` on other machines. Change them all together. Each product service in `compose.yaml` mounts `${CONFIG_DIR:-./config}/<service>` at `/config` and starts through `scripts/product-entrypoint.sh`. On every container start, the entrypoint:

- saves the image's original config file on the first start, then rewrites the live file as that original plus `config/<service>/additions.*`
- installs the other files in `/config`, such as `chronicle-local.gcfg` and `repos.conf`, or restores what the image had when `/config` doesn't provide one

Editing a file in `config/<service>/` and running `sh scripts/compose.sh restart <service>` therefore applies the change, and restarts never duplicate keys.

Chronicle stops at startup on any configuration key it doesn't recognize, and older bundled versions recognize fewer keys. Before adding a key to a `chronicle-local.gcfg`, check the README's "Settings to leave out", "Connect before 2026.11" and "Session events and LogOTLPEndpoint" sections, and the "Versions for this layout" section of `no-server/README.md`.

### The no-server overlay

`no-server/compose.yaml` puts `chronicle-server` in a profile nothing turns on, makes the products wait for `s3-setup` with `!override`, gives them the bucket credentials as environment variables, and bind-mounts `no-server/config/<service>/chronicle-local.gcfg` over `/config/chronicle-local.gcfg`. The products pass their environment to Chronicle, so no credentials file is needed. Products that bundle Chronicle 2026.06.1 stop Chronicle on the `[S3Storage] Endpoint` key, so this layout needs Connect 2026.09 or later and Workbench 2026.11 or later with the local stand-in.

### The legacy overlay

The legacy scripts set two variables before sourcing `lib.sh`:

- `COMPOSE_FILE=compose.yaml:legacy-v1/compose.yaml` layers the overlay, which adds the V1 server, swaps the product images to the `V1_*` versions, clears `depends_on` with `!reset`, and sets `INSTALL_V1_AGENT=1` so the entrypoint installs the V1 agent and runs it in a restart loop.
- `CONFIG_DIR=legacy-v1/state` makes the products mount that folder instead of `config/`.

`legacy-v1/state/` is gitignored. `legacy-v1/scripts/start.sh` recreates it as a copy of `legacy-v1/config/`, and `migrate-step.sh` copies the main setup's `config/<service>/` files into it as each host moves. Change legacy behavior in `legacy-v1/config/`, not in `state/`.

### Other services and output

- `s3-setup` is a one-shot container that creates the `chronicle-v2` bucket and applies `config/s3/lifecycle.json`. `config/s3/identities.json` defines the server's identity and the read-only report identity.
- `aws` and `report` are in the `tools` Compose profile and run only through `compose run`, from `aws.sh` and `run-report.sh`.
- `.state/` holds runtime files such as `.state/connect-admin-key`, the content IDs of the published dashboards, and the `check-data.sh` download, and `reports/` holds the report output. Both are gitignored.

## Writing

Commit messages follow `type(scope): lowercase summary`, for example `fix(migrate-step): ...` or `docs(legacy): ...`.

The READMEs state tested facts, with the versions they were tested on. When a change affects a setting or a version boundary, update the matching README section and its version table.

The READMEs follow the Posit documentation style guide: no contractions, serial commas, no possessives on product names, the long product name (such as Posit Connect) on first mention, and acronyms spelled out on first use unless the guide excepts them.
