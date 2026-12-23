# Without a separate server

The demo can also run with no separate Posit Chronicle server. The built-in Chronicle of each product then runs its own server beside its agent, and stores its data in the shared bucket. The reports still show all products together, because Chronicle combines their data in the bucket as it does with one server.

```text
Connect (dept-a) ───────── built-in Chronicle agent and server ──┐
Workbench A (dept-a) ───── built-in Chronicle agent and server ──┤
Workbench B (dept-b) ───── built-in Chronicle agent and server ──┼──> SeaweedFS bucket
Package Manager (shared) ─ built-in Chronicle agent and server ──┘    (stands in for S3)
```

To start this layout, run this command:

```sh
sh scripts/start.sh --no-server
```

`start.sh` records the choice in `.state/`, so `compose.sh`, `check-server.sh`, and `refine.sh` use the same layout until you run `sh scripts/start.sh` without the option.

The [compose.yaml](compose.yaml) file in this folder makes these changes to the main setup:

- It does not start the `chronicle-server` container.
- It gives each product the bucket credentials.
- It replaces the `chronicle-local.gcfg` file of each product with the one in [config/](config/).

## Settings

The [config/connect/chronicle-local.gcfg](config/connect/chronicle-local.gcfg) file for Posit Connect replaces the `[Server]` section of the [main setup](../README.md#connect) file with these sections:

```ini
[Server]
Enabled = true

[LocalStorage]
Enabled = false

[S3Storage]
Enabled = true
Bucket = chronicle-v2
Region = us-east-1
Endpoint = http://s3:8333
```

- `[Server] Enabled = true` with no `Address` runs the server in the product, and the agent sends to it.
- Only the local Amazon Simple Storage Service (S3) stand-in needs `Endpoint`. Leave it out on Amazon S3. The other [S3Storage settings](https://docs.posit.co/chronicle/appendix/library/advanced-configuration.html#s3storage), such as `Prefix`, work here too.
- `[LocalStorage] Enabled = false` turns off the local storage that the product configures for Chronicle. Connect still needs `LocalStorageEnabled = true` in its own configuration file.

The `chronicle-local.gcfg` files for Posit Workbench and Posit Package Manager make the same change. The configuration files of the products themselves stay the same as in the main setup.

Each product keeps its server identifier (ID) beside the configuration it generates for Chronicle: in `/etc/rstudio-connect/chronicle/` for Connect, `/var/lib/rstudio-server/` for Workbench, and `/etc/rstudio-pm/chronicle/` for Package Manager. On a container platform, keep that directory on persistent storage.

## Credentials

Every product host needs the permissions that [Permissions](../README.md#permissions) lists for the Chronicle server. The products pass their own environment to Chronicle, so the demo sets `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` on each product container. On AWS, give each product host an Identity and Access Management (IAM) role instead.

## Compared with a separate server

- Every product host has credentials that can write to and delete from the bucket. With a separate server, only the server has them.
- Each server runs the Chronicle version that its product bundles, so the products can run different versions. Content types on Connect content hits need 1.7.0, and the S3 encryption settings need 1.9.0. The 2026.11 releases bundle 1.6.0, which has neither. Connect 2026.12.0 (1.11.2), Workbench 2026.12.1 (1.10.0), and Package Manager 2026.12.0 (1.11.1) are new enough for both.
- You run one fewer service.

## Refining the data

`sh scripts/refine.sh` runs `chronicle restructure` in every product, because each server compacts only its own data, which means combining its small files into hourly files. The last run, in Connect, aggregates the hourly files of all products and curates the result. `sh scripts/check-server.sh` prints the status of the server in each product.

Only one server aggregates and curates at a time. The servers coordinate through a lock in the bucket, which needs the conditional writes that `sh scripts/check-s3.sh` checks.

## Versions for this layout

Products that bundle Chronicle 2026.06.1 cannot use the local S3 stand-in. That version does not recognize `Endpoint`, and Chronicle stops at startup with the error `can't store data at section "S3Storage", variable "Endpoint"`. The demo did not test these releases on Amazon S3, where you leave out `Endpoint`.

| Product | Bundled Chronicle | Recognizes `Endpoint` |
|---|---|---|
| Connect 2026.06.0 to 2026.08.1 | 2026.06.1 | no |
| Connect 2026.09.0 and later | 1.2.4 and later | yes |
| Workbench 2026.06.0 to 2026.10.1 | 2026.06.1 | no |
| Workbench 2026.11.1 and later | 1.6.0 and later | yes |
| Package Manager 2026.09.0 and later | 1.2.0 and later | yes |

Tests of this layout covered two sets of releases: Connect 2026.11.1, Workbench 2026.11.1, and Package Manager 2026.11.2, then Connect 2026.12.0, Workbench 2026.12.1, and Package Manager 2026.12.0. With both sets, data from every product reached the bucket, and the curated data had users and sessions from both departments. On Connect 2026.12.0, content hits also had content types. Package Manager 2026.09.0 also stored its data in the bucket. Connect 2026.06.0 and Workbench 2026.10.1 stopped Chronicle on `Endpoint`. The other rows of the table follow from the bundled version and were not tested.

When Chronicle stops this way, Connect logs only `Failed to start Chronicle: Chronicle failed to become ready: timeout waiting for Chronicle socket`. To see the error from Chronicle itself, run this command in the Connect container as the `posit-chronicle` user:

```sh
/opt/rstudio-connect/ext/chronicle-<architecture> start --config /etc/rstudio-connect/chronicle/connect-chronicle.gcfg
```
