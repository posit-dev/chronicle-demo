# Chronicle setup example

This repository runs Posit Team on Docker Compose: Posit Connect, Posit Workbench, and Posit Package Manager, with Posit Chronicle collecting usage data from all of them. It shows the [Separate Agent and Server Deployment](https://docs.posit.co/chronicle/appendix/library/server-agent.html): the Chronicle agent built into each product sends its data to one Chronicle server, which stores it in Amazon Simple Storage Service (S3).

The demo can also run without the separate server, with each product storing its data in the same bucket ([no-server/README.md](no-server/README.md)). [legacy-v1/README.md](legacy-v1/README.md) rehearses moving off the legacy, separately installed Chronicle.

## Quick start

1. Install Docker with Docker Compose 2.24 or later, on macOS or Linux, amd64 or arm64. Give Docker at least 4 GB of memory. Allow network access to Docker Hub, `ghcr.io`, GitHub, and CRAN.
2. Put a license file for each product in `licenses/` (see [licenses/README.md](licenses/README.md)). Workbench session data needs the Monitoring feature in the Workbench license.
3. Start everything:

   ```sh
   sh scripts/start.sh
   ```

   The first start pulls the images and takes several minutes. When it finishes, it prints the URLs and logins.
4. Sign in to Workbench A at http://localhost:8787 and Workbench B at http://localhost:8788 as `demo` with the password `chronicle-demo`. Start an R session on each, and install a package in one of them:

   ```r
   install.packages("jsonlite")
   ```

   The package comes from the demo Package Manager, so Package Manager sends data too.
5. Wait a minute, then check that data from every product has reached the bucket:

   ```sh
   sh scripts/check-data.sh
   ```

   You can also browse the files at http://localhost:8888/buckets/chronicle-v2/ in a web browser.
6. Publish the usage report and the Connect and Workbench dashboards to Connect:

   ```sh
   sh scripts/publish-reports.sh
   ```

   The first run takes about a minute. The script prints a URL for each dashboard. Sign in to Connect at http://localhost:3939 as `admin` with the password `chronicle-demo`, and open each one. They show no data yet, but publishing and opening them gives Connect deployments and content hits to report.
7. Wait a minute, then curate today's data immediately, rather than the next day:

   ```sh
   sh scripts/refine.sh
   ```

   Reload the dashboards. The usage report now shows active users, content hits, and content deployments for Connect, and active users and sessions for Workbench.
8. Stop everything and remove its data:

   ```sh
   sh scripts/stop.sh
   ```

## The setup

```text
Connect (dept-a) ───────── built-in Chronicle agent ──┐
Workbench A (dept-a) ───── built-in Chronicle agent ──┤
Workbench B (dept-b) ───── built-in Chronicle agent ──┼──HTTP──> Chronicle server ──> SeaweedFS bucket
Package Manager (shared) ─ built-in Chronicle agent ──┘           (own container)       (stands in for S3)
```

- Each product runs in its own container, as on its own host. Its built-in Chronicle runs as an agent only.
- The Chronicle server runs in its own container, standing in for its own host.
- SeaweedFS, an S3-compatible store, stands in for Amazon S3.
- Two Workbench servers stand for two departments. The value in parentheses is the `Environment` setting of each server (see [Data per department](#data-per-department)).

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

Each product release bundles a Chronicle version, which is the version of its agent. The default releases all bundle Chronicle 1.6.0. Connect and Workbench include Chronicle from 2026.06, and Package Manager from 2026.09. Connect before 2026.11 needs the setting in [Connect before 2026.11](#connect-before-202611), and `scripts/start.sh` stops with an error until Connect has it. The Workbench files already include the line that [Session events and LogOTLPEndpoint](#session-events-and-logotlpendpoint) describes.

## Scripts

`sh scripts/start.sh` always starts clean: it removes the containers and data of any earlier run of either setup. Later starts take about 30 seconds. It prints the logins:

```text
  Service               URL                                          Login
  Connect               http://localhost:3939                        admin / chronicle-demo
  Workbench A (dept-a)  http://localhost:8787                        demo / chronicle-demo
  Workbench B (dept-b)  http://localhost:8788                        demo / chronicle-demo
  Package Manager       http://localhost:4242                        none
  S3 file browser       http://localhost:8888/buckets/chronicle-v2/  none
```

Docker publishes the ports on `127.0.0.1` only. The Connect administrator has an API key in `.state/connect-admin-key`.

`sh scripts/stop.sh` stops everything and removes its data. It keeps the R packages that the usage report installs, in the `chronicle-example_report-library-<R version>` Docker volume. Remove that volume with `docker volume rm`.

These scripts check a running setup, and each exits with an error when its check fails:

- `sh scripts/check-data.sh` copies `private/` and `hourly/` from the bucket and prints the metrics, hosts, and `Environment` values it finds. It passes once data has arrived from all three products, from both Workbench servers, and for all three `Environment` values.
- `sh scripts/check-data.sh --host workbench-b --env dept-b --metric pwb_` checks the data of one host.
- `sh scripts/check-server.sh` runs `chronicle status` in the server, which shows its storage and the hosts sending to it.
- `sh scripts/check-s3.sh` checks that the store supports what the server needs, including conditional writes.

The server aggregates each day into `daily/` and `curated/`, where the reports read it, shortly after 06:00 Coordinated Universal Time (UTC) the next day ([Data Management](https://docs.posit.co/chronicle/appendix/library/chronicle-data.html)). `refine.sh` does that immediately for one day:

```sh
sh scripts/refine.sh              # today (UTC), including the current hour
sh scripts/refine.sh 2026-12-14   # a given day
```

`refine.sh` runs `chronicle restructure`, which Chronicle does not document. Use it only in the demo.

To apply an edited product configuration file, run `sh scripts/compose.sh restart <service>`. `scripts/compose.sh` runs `docker compose` with the settings the other scripts use.

## The Chronicle server

The server runs the `ghcr.io/posit-dev/chronicle` image, which since Chronicle 1.11.0 is a server with its agent turned off. It listens on port 5252. These environment variables in [compose.yaml](compose.yaml) switch its storage from local disk to S3:

```sh
CHRONICLE_LOCALSTORAGE_ENABLED=false
CHRONICLE_S3STORAGE_ENABLED=true
CHRONICLE_S3STORAGE_BUCKET=chronicle-v2
CHRONICLE_S3STORAGE_REGION=us-east-1
CHRONICLE_S3STORAGE_ENDPOINT=http://s3:8333
```

- Only the local S3 stand-in needs `CHRONICLE_S3STORAGE_ENDPOINT`. Leave it out on Amazon S3.
- The other [S3Storage settings](https://docs.posit.co/chronicle/appendix/library/advanced-configuration.html#s3storage) work the same way, such as `CHRONICLE_S3STORAGE_PREFIX`. Set `CHRONICLE_S3STORAGE_SERVERSIDEENCRYPTION=aws:kms` and `CHRONICLE_S3STORAGE_KMSKEYID` only if the bucket policy denies uploads that do not request encryption.
- The S3 credentials come from `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`. On AWS, give the server an Identity and Access Management (IAM) role instead.
- The server keeps its server identifier (ID) in `/var/lib/posit-chronicle`. Keep that directory on persistent storage that user and group 1000 can write to, as the demo does with a named volume. Otherwise each restart gets a new server ID and loses up to the current hour of data.

The product hosts need only network access to port 5252 on the server. Only the server and whoever runs the usage report need access to the bucket.

For Transport Layer Security (TLS) between the agents and the server, see [Separate Agent and Server Deployment](https://docs.posit.co/chronicle/appendix/library/server-agent.html). Every bundled Chronicle since 2026.06.1 recognizes `SkipTLSVerify`. The demo sends over plain HTTP and does not test TLS.

A separate server runs a Chronicle version you choose, apart from product releases. Content types on Connect content hits need a 1.7.0 or later server and a Connect release that sends them, as Connect 2026.11.1 does. The S3 encryption settings need a 1.9.0 or later server.

The same image runs on any container platform, and the `posit-chronicle` Helm chart (0.6.0 and later) deploys it on Kubernetes. If your hosts cannot pull from `ghcr.io`, mirror the image into a private registry.

The server can also run on one of the product hosts, as the [public docs](https://docs.posit.co/chronicle/appendix/library/server-agent.html) describe, with the Chronicle version that product bundles. From Connect 2026.11, Connect stops Chronicle if its agent is turned off, so a Connect host that runs the server keeps its agent on. The demo does not run this layout.

## Storage

A one-shot container, `s3-setup`, creates the `chronicle-v2` bucket in [SeaweedFS](https://github.com/seaweedfs/seaweedfs) and applies its lifecycle rules.

### Bucket settings for Amazon S3

Use a new, empty bucket that no other service uses. Block public access and use default encryption. Do not use object lock, because you cannot turn it off later, and Chronicle deletes and rewrites files. Versioning is optional. If it is on, add a rule that expires noncurrent versions after a few days.

The Chronicle retention settings apply only to local storage, so on S3 the lifecycle rules of the bucket decide what it keeps. The [config/s3/lifecycle.json](config/s3/lifecycle.json) file has the rules for the demo:

- `hourly/` and `private/`: 7 days
- `daily/` and `curated/`: 400 days, about 13 months

The usage report reads 12 months of daily data. With a prefix set, put it in front of each path.

### Permissions

The Chronicle server needs `s3:ListBucket` on the bucket and `s3:GetObject`, `s3:PutObject`, and `s3:DeleteObject` on its objects, plus `kms:GenerateDataKey` and `kms:Decrypt` if the bucket uses a Key Management Service (KMS) key ([AWS S3 storage](https://docs.posit.co/chronicle/appendix/library/aws-s3.html)). Whoever runs the usage report needs only `s3:ListBucket` and `s3:GetObject`, plus `kms:Decrypt` with KMS. The demo has a store identity for each, in [config/s3/identities.json](config/s3/identities.json).

### Commands

`scripts/aws.sh` runs the AWS CLI against the local store, so it takes the same arguments you use with Amazon S3. With `--as reports`, it uses the read-only identity.

| In the demo | On Amazon S3 |
|---|---|
| `sh scripts/aws.sh s3 ls s3://chronicle-v2/private/ --recursive` | `aws s3 ls s3://<bucket>/private/ --recursive` |
| `sh scripts/aws.sh s3api get-bucket-lifecycle-configuration --bucket chronicle-v2` | `aws s3api get-bucket-lifecycle-configuration --bucket <bucket>` |
| set up by `s3-setup` | `aws s3api put-bucket-lifecycle-configuration --bucket <bucket> --lifecycle-configuration file://config/s3/lifecycle.json` |
| `sh scripts/aws.sh --as reports s3 ls s3://chronicle-v2/` | the same command with the credentials of the report reader |

## Product settings

Each server has its own folder in [config/](config/), as each real host has its own files. On every start, the container adds the `additions` file in the folder to the configuration file of the product and installs the other files in the folder.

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

The [Connect Chronicle docs](https://docs.posit.co/connect/admin/chronicle/) explain these settings. Keep `LocalStorageEnabled = true`, because from 2026.11 Connect does not start Chronicle without a storage backend, even as an agent only. The file also points Connect at the demo Package Manager for R packages.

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

The demo shortens the scrape intervals to the minimum, 10 seconds, so data appears quickly. Leave them out in production.

#### Connect before 2026.11

Connect releases before 2026.11 stop a Chronicle that runs as an agent only. Connect keeps running and logs only "Failed to start Chronicle: Chronicle failed to become ready: timeout waiting for Chronicle socket".

On those releases, set `Enabled = true` under `[Server]` and keep `Address`. Chronicle then also runs an idle local server, and the agent still sends everything to `Address`. `Enabled = true` also works on 2026.11 and later, so one setting can cover a mix of releases.

| Connect | Bundled Chronicle | `[Server] Enabled` |
|---|---|---|
| 2026.06.0 to 2026.08.1 | 2026.06.1 | `true` |
| 2026.09.0 | 1.2.4 | `true` |
| 2026.10.0 | 1.3.0 | `true` |
| 2026.11.0 and later | 1.6.0 and later | `false` |

Tests of both settings covered 2026.06.1, 2026.07.0, 2026.08.1, 2026.09.0, 2026.10.0, and 2026.11.0.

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

The [Workbench Chronicle docs](https://docs.posit.co/ide/server-pro/admin/auditing_and_monitoring/chronicle.html) explain these settings. The `otel-*` lines send session events, which need the Monitoring feature in the Workbench license.

The `chronicle-local.gcfg` file goes in `/etc/rstudio/`. It matches the Connect file, with `[Workbench]` in place of `[Connect]` and one more line under `[Workbench]`:

```ini
LogOTLPEndpoint = 127.0.0.1:5959
```

Workbench A and Workbench B differ only in `Environment`. On a Workbench server with more than one node, every server node needs these settings.

#### Session events and LogOTLPEndpoint

Workbench before 2026.11 copies the `otel-logs-endpoint` URL into the configuration it generates for Chronicle. The Chronicle it bundles, 2026.06.1, then stops its collector with "too many colons in address", and no Workbench data reaches the server. The `LogOTLPEndpoint` line replaces the copied URL, and it is harmless from 2026.11.

Keep the full URL, with `/v1/logs`, in `otel-logs-endpoint`. Do not move the URL to `otel-endpoint`, because from 2026.10 Workbench then loses session events.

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

Set [`[Agent] Environment`](https://docs.posit.co/chronicle/appendix/library/advanced-configuration.html#environment) on every server to the department that server belongs to. In the demo, Workbench A sends `dept-a`, Workbench B sends `dept-b`, and the two are otherwise identical. Servers that send to one Chronicle server also need distinct host names.

The Connect and Workbench dashboards in chronicle.reports can filter by environment. The usage report and its JSON count all servers together.

## Usage report

The [chronicle.reports](https://github.com/posit-dev/chronicle-reports) package reads the curated data. Its README describes the dashboards, the JSON export, and what the report contains. Before running a report, give it data: start a few R sessions on each Workbench server, install a package, and run `sh scripts/refine.sh`.

### Published on Connect

`sh scripts/publish-reports.sh` deploys the usage report, the Connect dashboard, and the Workbench dashboard from the chronicle.reports release that `CHRONICLE_REPORTS_VERSION` sets, with the read-only report credentials. It prints the URL of each. Running it again redeploys the same three content items. Connect installs their R packages from the demo Package Manager, so the installs appear in the Package Manager data.

The usage report has a Download data (JSON) button, which saves the same JSON that `run-report.sh` writes.

On your own Connect server, publish the dashboards as the [chronicle.reports README](https://github.com/posit-dev/chronicle-reports#publishing-to-posit-connect) describes, with `CHRONICLE_BASE_PATH` set to the bucket path. On AWS, the dashboards can use the [Connect AWS integration](https://docs.posit.co/connect/admin/chronicle/#granting-content-access-to-chronicle-data) instead of keys.

### As a scheduled R script

The JSON export needs only R and read access to the bucket, so it can run on a schedule on any machine.

```sh
sh scripts/run-report.sh
```

This command runs [scripts/usage-report.R](scripts/usage-report.R) in a plain R container with the read-only identity, and writes `reports/chronicle-usage.json`. The first run takes under a minute, because it installs packages, and the report needs the setup running. The JSON has no user, content, host, or environment identifiers, so you can share it, for example with Posit. `sh scripts/check-report.sh` runs it and checks that the JSON parses and that the curated data has both departments. `--sessions` also checks the session data of both departments.

On any machine with R 4.2 or later and the AWS credentials of a read-only identity, run the same script:

```sh
Rscript usage-report.R s3://<bucket>/<prefix> chronicle-usage.json
```

This crontab line runs it at 06:00 on the first day of each month:

```text
0 6 1 * * cd /opt/chronicle-report && Rscript usage-report.R s3://<bucket>/<prefix> chronicle-usage-$(date +\%Y-\%m).json
```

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
- `AWS_ENDPOINT_URL` points chronicle.reports at the local store. On Amazon S3, leave it out.

A fresh setup shows one partial month. To see more months, run the dashboards against the [sample data](https://github.com/posit-dev/chronicle-reports#sample-data) in the package.

## Moving from the legacy Chronicle agent and server

Before Posit built Chronicle into Connect and Workbench, sites installed it separately, as the `posit-chronicle` server and `posit-chronicle-agent` packages. That setup is legacy. If you run it, [legacy-v1/README.md](legacy-v1/README.md) starts it in Docker and walks through moving it to the setup above, one step at a time.

## Later

- Automated tests that run these scripts in CI
- TLS between the agents and the server, with a local certificate authority
- Kubernetes examples that run
