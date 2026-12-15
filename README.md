# Chronicle setup example

This repository runs Posit Team on Docker Compose: Posit Connect, Posit Workbench, and Posit Package Manager, with Posit Chronicle collecting usage data from all of them. It shows the [Separate Agent and Server Deployment](https://docs.posit.co/chronicle/appendix/library/server-agent.html). The Chronicle agent built into each product sends its data to one Chronicle server, which stores it in Amazon Simple Storage Service (S3).

The default setup, where each product runs its own Chronicle server beside its agent, is fully supported and is the simplest choice for many sites. This repository shows the other layout, for sites that want all usage data in one place. It can also run without the separate server, with each product storing its data in the same bucket (see [Without a separate server](#without-a-separate-server)). It also shows how to move off the legacy, separately installed Chronicle.

## Quick start

1. Install Docker with Docker Compose 2.24 or later, and give Docker at least 4 GB of memory.
2. Put a license file for each product in `licenses/`: `connect.lic`, `workbench.lic`, and `package-manager.lic`.
3. Start everything:

   ```sh
   sh scripts/start.sh
   ```

   The first start pulls the images and takes several minutes. When it finishes, it prints the URLs and logins.
4. Sign in to Workbench A at http://localhost:8787 and Workbench B at http://localhost:8788 as `demo` with the password `chronicle-demo`. Start an R session on each, and install a package in one of them:

   ```r
   install.packages("jsonlite")
   ```

   The package comes from the demo's Package Manager, so Package Manager sends data too.
5. Wait a minute, then check that data from every product has reached the bucket:

   ```sh
   sh scripts/check-data.sh
   ```

   You can also browse the files at http://localhost:8888/buckets/chronicle-v2/ in a web browser.
6. Publish the usage report and the Connect and Workbench dashboards to Connect:

   ```sh
   sh scripts/publish-reports.sh
   ```

   The first run takes about a minute. The script prints a URL for each dashboard. Sign in to Connect at http://localhost:3939 as `admin` with the password `chronicle-demo`, and open each one. They show no data yet. Publishing the dashboards and opening them gives Connect deployments and content hits to report.
7. Wait a minute, then curate today's data immediately, rather than the next day:

   ```sh
   sh scripts/refine.sh
   ```

   Reload the dashboards. The usage report now shows active users, content hits, and content deployments for Connect, and active users and sessions for Workbench.
8. Stop everything and remove its data:

   ```sh
   sh scripts/stop.sh
   ```

The rest of this README explains each part.

## The setup

```text
Connect (dept-a) ───────── built-in Chronicle agent ──┐
Workbench A (dept-a) ───── built-in Chronicle agent ──┤
Workbench B (dept-b) ───── built-in Chronicle agent ──┼──HTTP──> Chronicle server ──> SeaweedFS bucket
Package Manager (shared) ─ built-in Chronicle agent ──┘           (own container)       (stands in for S3)
```

- Each product runs in its own container, as on its own host. Its built-in Chronicle runs as an agent only.
- The Chronicle server runs in its own container, standing in for its own host. It can also run on one of the product hosts (see [Running the server on a product host](#running-the-server-on-a-product-host)), or not at all (see [Without a separate server](#without-a-separate-server)).
- SeaweedFS, an S3-compatible store, stands in for Amazon S3.
- Two Workbench servers stand for two departments. The value in parentheses is the `Environment` setting of each server, which keeps the data of the departments apart (see [Data per department](#data-per-department)).

## Prerequisites

- Install Docker with Docker Compose 2.24 or later, on macOS or Linux, amd64 or arm64. Give Docker at least 4 GB of memory. The demo uses about 2.6 GB once sessions are running and Package Manager has synced CRAN.
- Put a license file for each product in `licenses/`. See [licenses/README.md](licenses/README.md). Workbench session data needs the Monitoring feature in the Workbench license.
- Allow network access to Docker Hub, `ghcr.io`, GitHub, and CRAN.

The scripts are Portable Operating System Interface (POSIX) shell scripts and need nothing else installed.

## Versions

The [.env](.env) file sets every version:

| Variable | Default | What it sets |
|---|---|---|
| `CONNECT_VERSION` | 2026.11.1 | the `posit/connect` image |
| `WORKBENCH_VERSION` | 2026.11.1 | the `posit/workbench` image, for both Workbench servers |
| `PACKAGE_MANAGER_VERSION` | 2026.11.2 | the `posit/package-manager` image |
| `CHRONICLE_SERVER_VERSION` | 1.11.1 | the `ghcr.io/posit-dev/chronicle` server image |
| `SEAWEEDFS_VERSION` | 4.57 | the S3 stand-in |
| `AWS_CLI_VERSION` | 2.43.7 | the AWS CLI that the scripts use |
| `R_VERSION` | 4.6.2 | the `rocker/r-ver` image that runs the usage report |
| `CHRONICLE_REPORTS_VERSION` | 1.2.0 | the chronicle.reports package |

Edit `.env`, or override a value for one run:

```sh
WORKBENCH_VERSION=2026.10.1 sh scripts/start.sh
```

For Connect before 2026.11, first make the change in [Connect before 2026.11](#connect-before-202611). `scripts/start.sh` stops with an error until you do.

Each product release bundles a particular Chronicle version, and that version is the version of the agent. `CHRONICLE_SERVER_VERSION` sets the version of the server. The defaults bundle these versions:

| Product release | Bundled Chronicle |
|---|---|
| Connect 2026.11.1 | 1.6.0 |
| Workbench 2026.11.1 | 1.6.0 |
| Package Manager 2026.11.2 | 1.6.0 |

Connect and Workbench include Chronicle from 2026.06, and Package Manager from 2026.09.

## Start and stop

```sh
sh scripts/start.sh
```

The first start pulls the images and takes several minutes. Later starts take about 30 seconds. The script always starts clean: it removes the containers and data of any earlier run. When it finishes, it prints the logins:

```text
  Service               URL                                          Login
  Connect               http://localhost:3939                        admin / chronicle-demo
  Workbench A (dept-a)  http://localhost:8787                        demo / chronicle-demo
  Workbench B (dept-b)  http://localhost:8788                        demo / chronicle-demo
  Package Manager       http://localhost:4242                        none
  S3 file browser       http://localhost:8888/buckets/chronicle-v2/  none
```

- The Connect administrator has an API key in `.state/connect-admin-key`.
- R sessions on Workbench install packages from the demo's Package Manager, so package installs show up in the Chronicle data from Package Manager. The Package Manager image creates its `cran` repository itself.
- Docker publishes the ports on `127.0.0.1` only. If one is already in use, `start.sh` stops with the Docker error "address already in use".

Stop everything and remove its data with this command:

```sh
sh scripts/stop.sh
```

It keeps the R packages that the usage report installs, in the `chronicle-example_report-library-<R version>` Docker volume, so the next report does not install them again. Remove that volume with `docker volume rm`.

## The Chronicle server

The server runs the `ghcr.io/posit-dev/chronicle` image, which since Chronicle 1.11.0 is a server with its agent turned off. It listens on port 5252. The configuration file in the image stores data on local disk, and these environment variables in [compose.yaml](compose.yaml) switch it to S3:

```sh
CHRONICLE_LOCALSTORAGE_ENABLED=false
CHRONICLE_S3STORAGE_ENABLED=true
CHRONICLE_S3STORAGE_BUCKET=chronicle-v2
CHRONICLE_S3STORAGE_REGION=us-east-1
CHRONICLE_S3STORAGE_ENDPOINT=http://s3:8333
```

- Only the local S3 stand-in needs `CHRONICLE_S3STORAGE_ENDPOINT`. Leave it out on Amazon S3.
- The S3 credentials come from the standard `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` variables. On AWS, give the server an Identity and Access Management (IAM) role instead.
- These variables are optional:
  - `CHRONICLE_S3STORAGE_PREFIX` puts all data under a prefix in the bucket.
  - `CHRONICLE_S3STORAGE_SERVERSIDEENCRYPTION=aws:kms` and `CHRONICLE_S3STORAGE_KMSKEYID=<key ARN>` request Key Management Service (KMS) encryption on every write. Set them only if the bucket policy denies uploads that do not request encryption. Otherwise, S3 applies the default encryption of the bucket.

The server keeps one thing on its own disk: its server identifier (ID), in `/var/lib/posit-chronicle`. The demo keeps that directory on a named volume. Without persistent storage there, each restart gets a new server ID and loses up to the current hour of data. Any persistent volume that user and group 1000 can write to works, such as a network file system on a container platform. The image runs as that user and group.

The product hosts need only network access to the port of the server. They never get bucket credentials. Only the server and whoever runs the usage report need access to the bucket. Without a separate server, each product host gets the bucket credentials instead.

The agents in the demo send over plain HTTP. If a load balancer in front of the server terminates TLS, set `Address` to the `https://` URL of the load balancer. The agent skips verifying the certificate of the server unless `chronicle-local.gcfg` sets `SkipTLSVerify = false` under `[Server]`. Set that once the product hosts trust the certificate. Every bundled Chronicle version since 2026.06.1 recognizes the key, so it is safe on older product releases. The demo does not test TLS connections.

A separate server runs a Chronicle version you choose, apart from product releases. Some features depend only on the version of the server, such as the S3 encryption settings (1.9.0). Content types on Connect content hits need a 1.7.0 or later server and a Connect release that includes the content type in its hit events, as Connect 2026.11.1 does.

The same image runs on any container platform, and the `posit-chronicle` Helm chart (0.6.0 and later) deploys it on Kubernetes. If your hosts cannot pull from `ghcr.io`, mirror the image into a private registry.

### Running the server on a product host

The server can also run on one of the product hosts, as the [public docs](https://docs.posit.co/chronicle/appendix/library/server-agent.html) describe. The version of the server is then the one that product bundles. From Connect 2026.11, Connect stops Chronicle if its agent is turned off. A Connect host that also runs the central server keeps its agent on and adds this setting to its `chronicle-local.gcfg` file:

```ini
[HTTP]
Listen = ":5252"
```

That server also needs S3 storage settings, which this README shows only as the environment variables of the separate server. The demo does not run this layout.

## Without a separate server

The demo can also run with no separate Chronicle server. The built-in Chronicle of each product then runs its own server beside its agent and stores its data in the shared bucket. Chronicle combines the data of every product in the bucket, as it does with one server, and the reports show all products together.

```text
Connect (dept-a) ───────── built-in Chronicle agent and server ──┐
Workbench A (dept-a) ───── built-in Chronicle agent and server ──┤
Workbench B (dept-b) ───── built-in Chronicle agent and server ──┼──> SeaweedFS bucket
Package Manager (shared) ─ built-in Chronicle agent and server ──┘    (stands in for S3)
```

Start this layout with this command:

```sh
sh scripts/start.sh --no-server
```

`start.sh` records the choice in `.state/`, so `compose.sh`, `check-server.sh`, and `refine.sh` use the same layout until you run `sh scripts/start.sh` without the option. The demo layers [no-server/compose.yaml](no-server/compose.yaml) over the main Compose file. That file leaves the `chronicle-server` container stopped, gives each product the bucket credentials, and replaces the `chronicle-local.gcfg` file of each product with its file in [no-server/config/](no-server/config/).

### Settings

The [no-server/config/connect/chronicle-local.gcfg](no-server/config/connect/chronicle-local.gcfg) file for Connect:

```ini
[Agent]
Environment = "dept-a"

[Server]
Enabled = true

[LocalStorage]
Enabled = false

[S3Storage]
Enabled = true
Bucket = chronicle-v2
Region = us-east-1
Endpoint = http://s3:8333

[Connect]
APIScrapeInterval = 10s
MetricsScrapeInterval = 10s
```

- `[Server] Enabled = true` with no `Address` runs the server in the product, and the agent sends to it.
- Only the local S3 stand-in needs `Endpoint`. Leave it out on Amazon S3.
- `[LocalStorage] Enabled = false` turns off the local storage that the product configures for Chronicle. Connect still needs `LocalStorageEnabled = true` in its own configuration file (see [Connect](#connect)), because from 2026.11 it does not start Chronicle without a storage backend.
- `Prefix` under `[S3Storage]` puts all data under a prefix in the bucket, as `CHRONICLE_S3STORAGE_PREFIX` does for the separate server.
- The files for Workbench and Package Manager have the same `[Agent]`, `[Server]`, `[LocalStorage]`, and `[S3Storage]` sections. The Workbench files keep the `[Workbench]` section shown in [Workbench](#workbench).
- The configuration files of the products themselves do not change.

Each product keeps its server ID beside the configuration it generates for Chronicle: in `/etc/rstudio-connect/chronicle/` for Connect, `/var/lib/rstudio-server/` for Workbench, and `/etc/rstudio-pm/chronicle/` for Package Manager. On a container platform, keep that directory on persistent storage, for the reason given in [The Chronicle server](#the-chronicle-server).

### Credentials

Every product host needs the policy of the Chronicle server in [Permissions](#permissions). Connect, Workbench, and Package Manager pass their own environment to Chronicle, so the demo sets `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` on each product container. On AWS, give each product host an IAM role instead.

### Compared with a separate server

- Every product host has credentials that can write to and delete from the bucket. With a separate server, only the server has them.
- The Chronicle version of each server is the version its product bundles, 1.6.0 in the 2026.11 releases. Content types on Connect content hits need 1.7.0, and the S3 encryption settings need 1.9.0, so neither is available in this layout with those releases.
- No server sits between the products and the bucket, so there is one fewer service to run.

### Refining the data

`sh scripts/refine.sh` runs `chronicle restructure` in every product, because each server compacts only its own data. Each run aggregates whatever has been compacted so far, so the last run, which is in Connect, aggregates the data of all products. `sh scripts/check-server.sh` prints the status of the server in each product.

The servers share the refinement work through a lock in the bucket, which needs the conditional writes that `sh scripts/check-s3.sh` checks.

### Versions for this layout

Products that bundle Chronicle 2026.06.1 cannot use the local S3 stand-in. That version does not recognize `Endpoint`, and Chronicle stops at startup with the error `can't store data at section "S3Storage", variable "Endpoint"`. The demo did not test these releases on Amazon S3, where `Endpoint` is left out.

| Product | Bundled Chronicle | Recognizes `Endpoint` |
|---|---|---|
| Connect 2026.06.0 to 2026.08.1 | 2026.06.1 | no |
| Connect 2026.09.0 and later | 1.2.4 and later | yes |
| Workbench 2026.06.0 to 2026.10.1 | 2026.06.1 | no |
| Workbench 2026.11.1 and later | 1.6.0 and later | yes |
| Package Manager 2026.09.0 and later | 1.2.0 and later | yes |

Tests of this layout covered Connect 2026.11.1, Workbench 2026.11.1, and Package Manager 2026.11.2. Data from every product reached the bucket, and the curated data had users and sessions from both departments. Package Manager 2026.09.0 also stored its data in the bucket. Connect 2026.06.0 and Workbench 2026.10.1 stopped Chronicle on `Endpoint`. Connect logs only "Failed to start Chronicle: Chronicle failed to become ready: timeout waiting for Chronicle socket", and Chronicle prints the error only when you run it yourself: `/opt/rstudio-connect/ext/chronicle-<architecture> start --config /etc/rstudio-connect/chronicle/connect-chronicle.gcfg` as the `posit-chronicle` user. The other rows of the table follow from the bundled version and were not tested.

## Storage

The demo uses [SeaweedFS](https://github.com/seaweedfs/seaweedfs) as its S3-compatible store. A one-shot container, `s3-setup`, creates the bucket and its lifecycle rules.

The demo names the bucket `chronicle-v2` after the `v2/` that Chronicle puts in its data paths, such as `curated/v2/`, which marks version 2 of its data models.

### Bucket settings for Amazon S3

Use a new, empty bucket that no other service uses. Block public access and use default encryption. Do not use object lock, because you cannot turn it off later, and Chronicle deletes and rewrites files as it compacts data. Versioning is optional. If it is on, add a rule that expires noncurrent versions after a few days, because compaction creates many of them.

Use lifecycle rules by prefix, because the Chronicle retention settings apply only to local storage. On S3, the rules of the bucket decide what it keeps. The [config/s3/lifecycle.json](config/s3/lifecycle.json) file has the rules for the demo:

- `hourly/` and `private/`: 7 days
- `daily/` and `curated/`: 400 days, about 13 months

The usage report reads daily data for content deployments across 12 months. Keep data longer if you need older numbers. With `CHRONICLE_S3STORAGE_PREFIX` set, put the prefix in front of each path.

### Permissions

The Chronicle server needs this policy:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    { "Effect": "Allow", "Action": "s3:ListBucket", "Resource": "arn:aws:s3:::<bucket>" },
    {
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
      "Resource": "arn:aws:s3:::<bucket>/*"
    }
  ]
}
```

Add `kms:GenerateDataKey` and `kms:Decrypt` on the key if the bucket uses a KMS key.

Whoever runs the usage report needs only `s3:ListBucket` on the bucket and `s3:GetObject` on its objects, plus `kms:Decrypt` with KMS. The demo has two store identities that match these two roles, in [config/s3/identities.json](config/s3/identities.json).

### Commands

`scripts/aws.sh` runs the AWS CLI against the local store. It takes the same arguments you use with Amazon S3, because it sets the endpoint itself. With `--as reports`, it uses the read-only identity.

| In the demo | On Amazon S3 |
|---|---|
| `sh scripts/aws.sh s3 ls s3://chronicle-v2/private/ --recursive` | `aws s3 ls s3://<bucket>/private/ --recursive` |
| `sh scripts/aws.sh s3api get-bucket-lifecycle-configuration --bucket chronicle-v2` | `aws s3api get-bucket-lifecycle-configuration --bucket <bucket>` |
| set up by `s3-setup` | `aws s3api put-bucket-lifecycle-configuration --bucket <bucket> --lifecycle-configuration file://config/s3/lifecycle.json` |
| `sh scripts/aws.sh --as reports s3 ls s3://chronicle-v2/` | the same command with the credentials of the report reader |

`sh scripts/check-s3.sh` checks that the store supports what the server needs, including the conditional writes that its lock between servers uses.

You can also browse the bucket at http://localhost:8888/buckets/chronicle-v2/ in a web browser.

## Product settings

Each server has its own folder in [config/](config/), as each real host has its own files. On every start, the container adds the `additions` file in the folder to the configuration file of the product and installs the other files in the folder. To apply an edited file, run `sh scripts/compose.sh restart <service>`. `scripts/compose.sh` runs `docker compose` with the settings the other scripts use.

Each product needs two changes. Turn on its built-in Chronicle, and give Chronicle a `chronicle-local.gcfg` file that makes it an agent only.

### Connect

The [config/connect/additions.gcfg](config/connect/additions.gcfg) file, added to `rstudio-connect.gcfg`:

```ini
[Metrics]
PrometheusListen = ":3232"

[OpenTelemetry]
Enabled = true

[Chronicle]
Enabled = true
LocalStorageEnabled = true
```

The file also points Connect at the Package Manager of the demo for R packages, which the [published dashboards](#published-on-connect) install.

Connect does not start with Chronicle on and no `PrometheusListen`, because Chronicle requires Prometheus metrics over a network address. From 2026.11, Connect does not start Chronicle without a storage backend enabled, even though an agent-only Chronicle never uses it. Keep `LocalStorageEnabled = true`.

The [config/connect/chronicle-local.gcfg](config/connect/chronicle-local.gcfg) file, installed to `/etc/rstudio-connect/chronicle/` and owned by the `posit-chronicle` user:

```ini
[Agent]
Environment = "dept-a"

[Server]
Enabled = false
Address = "http://chronicle-server:5252"

[Connect]
APIScrapeInterval = 10s
MetricsScrapeInterval = 10s
```

The demo shortens the scrape intervals to 10 seconds, the minimum, so data appears quickly. Leave them out in production.

#### Connect before 2026.11

Connect releases before 2026.11 stop a Chronicle that runs as an agent only. Connect waits 10 seconds for a socket that Chronicle creates only when its server runs. It then stops Chronicle and logs "Failed to start Chronicle: Chronicle failed to become ready: timeout waiting for Chronicle socket". Connect itself keeps running, so its log is the only sign.

On those releases, set `Enabled = true` under `[Server]` and keep `Address`. Chronicle then runs an idle local server that creates the socket, and the agent still sends everything to `Address`. `scripts/start.sh` stops with an error when `CONNECT_VERSION` needs this setting and the file still has `Enabled = false`.

| Connect | Bundled Chronicle | `[Server] Enabled` |
|---|---|---|
| 2026.06.0 to 2026.08.1 | 2026.06.1 | `true` |
| 2026.09.0 | 1.2.4 | `true` |
| 2026.10.0 | 1.3.0 | `true` |
| 2026.11.0 and later | 1.6.0 and later | `false` |

`Enabled = true` also works on 2026.11 and later, so one setting can cover a mix of Connect releases. Tests of both settings covered 2026.06.1, 2026.07.0, 2026.08.1, 2026.09.0, 2026.10.0, and 2026.11.0.

### Workbench

The [config/workbench-a/additions.conf](config/workbench-a/additions.conf) file, added to `/etc/rstudio/rserver.conf`:

```ini
chronicle-enabled=1
metrics-enabled=1
workbench-api-admin-enabled=1
otel-enabled=1
otel-logs-enabled=1
otel-logs-endpoint=http://127.0.0.1:5959/v1/logs
```

Workbench does not start Chronicle without `metrics-enabled=1`. With `workbench-api-admin-enabled=1`, Workbench gives Chronicle its own API token, so you do not create one. The `otel-*` lines send session events to Chronicle. They need the Monitoring feature in the Workbench license.

The `chronicle-local.gcfg` file goes in `/etc/rstudio/`. Workbench links it into `/var/lib/rstudio-server`, beside the configuration it generates for Chronicle. The file matches the Connect file, with `[Workbench]` in place of `[Connect]` and one more line under `[Workbench]`:

```ini
LogOTLPEndpoint = 127.0.0.1:5959
```

Workbench A and Workbench B differ only in `Environment`.

On a Workbench server with more than one node, every node needs these settings. Chronicle runs on the Workbench server nodes, not on the compute nodes where sessions run.

#### Session events and LogOTLPEndpoint

`otel-logs-endpoint` is the URL that Workbench sends session events to. `LogOTLPEndpoint` in Chronicle is the address it listens on, written as host and port. Workbench before 2026.11 copies the whole URL into the configuration it generates for Chronicle, and the Chronicle it bundles (2026.06.1) cannot listen on a URL. Its collector stops with "failed to run collector ... too many colons in address", and no Workbench data reaches the server. The `LogOTLPEndpoint` line in `chronicle-local.gcfg` replaces the copied URL. Chronicle 1.6.0, bundled from 2026.11, accepts either form, so the line is harmless there.

Keep the full URL, with `/v1/logs`, in `otel-logs-endpoint`, because Workbench sends to it exactly as written. Do not move the URL to `otel-endpoint` and leave a host and port in `otel-logs-endpoint`. That works before 2026.10. From 2026.10, `otel-logs-endpoint` takes precedence for session events, and Workbench loses them.

Tests of these settings covered Workbench 2026.06.0, 2026.07.1, 2026.08.2, 2026.09.0, 2026.10.1, and 2026.11.1. On each, Chronicle ran and the events of a new session reached the server.

### Package Manager

The [config/package-manager/additions.gcfg](config/package-manager/additions.gcfg) file, added to `rstudio-pm.gcfg`:

```ini
[Chronicle]
Enabled = true

[Metrics]
Enabled = true
```

The `chronicle-local.gcfg` file goes in `/etc/rstudio-pm/chronicle/`, with `Environment = "shared"` and the same `[Server]` section. Package Manager sends data only when someone downloads packages.

### Settings to leave out

Chronicle stops at startup on a configuration key it does not recognize. Use `[Server] Enabled`, `Address`, and `SkipTLSVerify`, which every bundled version since 2026.06 recognizes. Tests of `SkipTLSVerify` covered the Chronicle bundled in Workbench 2026.06.0 (2026.06.1) and Package Manager 2026.09.0 (1.2.0).

Leave `ProductID` out. Products before 2026.11 bundle a Chronicle that does not recognize it. On 2026.11 and later, check whether the product already writes one into the configuration it generates: `/etc/rstudio-connect/chronicle/` for Connect, and `/var/lib/rstudio-server/` for Workbench.

## Data per department

Chronicle stores `[Agent] Environment` from `chronicle-local.gcfg` as the `environment` column of every dataset. Set it on every server to the department that server belongs to. In the demo, Workbench A sends `dept-a`, Workbench B sends `dept-b`, and the two are otherwise identical.

The Connect and Workbench dashboards in chronicle.reports have an Environment filter. In the Workbench dashboard, **Sessions > Overview** shows the sessions started on each server apart: choose `dept-a`, `dept-b`, or All for both. The usage report and its JSON count all servers together. They do not split by environment.

Servers that send to one Chronicle server need distinct host names, because the agent adds the host name to everything it sends.

## Seeing it work

Within a minute of starting, the data from the agents reaches the bucket.

- `sh scripts/check-data.sh` copies `private/` and `hourly/` from the bucket and prints the metrics, hosts, and `Environment` values it finds. It passes once data has arrived from all three products, from both Workbench servers, and for all three `Environment` values. The data from Package Manager and the `shared` value appear after the first package install.
- `sh scripts/check-data.sh --host workbench-b --env dept-b --metric pwb_` checks the data of one host.
- `sh scripts/check-server.sh` runs `chronicle status` in the server, which shows its storage and the hosts sending to it.

The server compacts the data of each hour into `hourly/` a few minutes after the hour ends. It aggregates a day into `daily/` and `curated/`, where the reports read it, about 30 hours after the day starts in Coordinated Universal Time (UTC). To do that immediately for the data of one day, run one of these commands:

```sh
sh scripts/refine.sh              # today (UTC), including the current hour
sh scripts/refine.sh 2026-12-14   # a given day
```

`refine.sh` runs `chronicle restructure`, a hidden command that Chronicle does not document. It suits a demo. In production, let the server aggregate on its own schedule. Without a separate server, `refine.sh` and `check-server.sh` run in every product (see [Refining the data](#refining-the-data)).

## Usage report

The [chronicle.reports](https://github.com/posit-dev/chronicle-reports) package reads the curated data. First give the report some data. Sign in to each Workbench server, start a few R sessions, install a package, and run `sh scripts/refine.sh`.

### Published on Connect

```sh
sh scripts/publish-reports.sh
```

This command publishes the three dashboards in chronicle.reports to the Connect server of the demo: the usage report, the Connect dashboard, and the Workbench dashboard. It prints the URL of each. Sign in to Connect as `admin` to open them. The script does these things:

- It downloads the app code of the chronicle.reports release that `CHRONICLE_REPORTS_VERSION` sets, and deploys it through the Connect API with the administrator key in `.state/connect-admin-key`.
- It sets `CHRONICLE_BASE_PATH`, the read-only report credentials, and `AWS_ENDPOINT_URL` as environment variables on each dashboard.
- When you run it again, it redeploys the same three content items, whose IDs it keeps in `.state/`.

Connect installs the R packages of the dashboards from the Package Manager of the demo, so the installs appear in the Package Manager data. The `[RPackageRepository]` sections in [config/connect/additions.gcfg](config/connect/additions.gcfg) set this. The first deploy takes about a minute, and later deploys take seconds.

The usage report has a **Download data (JSON)** button, which saves the same JSON that `run-report.sh` writes.

On your own Connect server, publish the dashboards the same way, with `CHRONICLE_BASE_PATH` set to the bucket path. On Amazon S3, leave out `AWS_ENDPOINT_URL`. On AWS, chronicle.reports can use the Connect AWS integration for access to the bucket instead of keys.

### As a scheduled R script

The JSON export needs only R and read access to the bucket, not a Posit product or a server, so it can run on a schedule on any machine.

```sh
sh scripts/run-report.sh
```

This command runs [scripts/usage-report.R](scripts/usage-report.R) in a plain R container with the read-only identity, and writes `reports/chronicle-usage.json`. The first run takes under a minute, because it installs the pak and chronicle.reports packages and their dependencies. Later runs take a few seconds, because `scripts/stop.sh` keeps the installed packages. The report still needs the setup running.

On any machine with R 4.2 or later and the AWS credentials of a read-only identity, run the same script:

```sh
Rscript usage-report.R s3://<bucket>/<prefix> chronicle-usage.json
```

This crontab line runs it at 06:00 on the first day of each month:

```text
0 6 1 * * cd /opt/chronicle-report && Rscript usage-report.R s3://<bucket> chronicle-usage-$(date +\%Y-\%m).json
```

`sh scripts/check-report.sh` runs the report and checks that the JSON parses and that the curated data has both departments. `sh scripts/check-report.sh --sessions` also checks the session data of both departments.

### Interactively in Workbench

In an R session on Workbench A, run:

```r
Sys.setenv(
  AWS_ACCESS_KEY_ID = "reports",
  AWS_SECRET_ACCESS_KEY = "reports-demo-secret",
  AWS_ENDPOINT_URL = "http://s3:8333",
  AWS_REGION = "us-east-1"
)
pak::pak("posit-dev/chronicle-reports@v1.2.0")

tables <- chronicle.reports::chronicle_usage_data("s3://chronicle-v2")
chronicle.reports::chronicle_usage_to_json(tables, "chronicle-usage.json")

chronicle.reports::chronicle_run_app("usage", "s3://chronicle-v2")
chronicle.reports::chronicle_run_app("workbench", "s3://chronicle-v2")
chronicle.reports::chronicle_run_app("connect", "s3://chronicle-v2")
```

- If the pak package is not installed, run `install.packages("pak")` first.
- `AWS_ENDPOINT_URL` points Arrow, which chronicle.reports uses to read S3, at the local store. On Amazon S3, leave it out, and the plain `s3://` path works.

A fresh setup shows one partial month. To see a full year, run the dashboards against the sample data in the package:

```r
chronicle.reports::chronicle_run_app("usage", chronicle.reports::chronicle_sample_data())
```

### What the report contains

- The report has monthly counts of active users, content hits, content deployments, and Workbench sessions started, for the 12 months up to the day it runs.
- It splits the counts by product ID, content type, and IDE.
- It has no user, content, host, or environment identifiers, so you can share the JSON, for example with Posit.
- The first complete month is the first full calendar month after the last server starts sending.

## Moving from the legacy Chronicle agent and server

Before Posit built Chronicle into Connect and Workbench, sites installed it separately, as the `posit-chronicle` server and `posit-chronicle-agent` packages. That setup is legacy, and nobody needs to install it. If you run it, [legacy-v1/README.md](legacy-v1/README.md) starts the legacy setup in Docker and walks through moving it to the setup above, one step at a time.

## Later

- Automated tests that run these scripts in CI
- TLS between the agents and the server, with a local certificate authority
- Kubernetes examples that run
