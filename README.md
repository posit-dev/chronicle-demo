# Chronicle demo

This repository runs Posit Team (Posit Connect, Posit Workbench, and Posit Package Manager) on Docker Compose, with Posit Chronicle collecting usage data from all three. It follows the [Separate Agent and Server Deployment](https://docs.posit.co/chronicle/appendix/library/server-agent.html) in the Chronicle docs. The Chronicle agent built into each product sends its data to one Chronicle server, which stores the data in a bucket. A local store stands in for Amazon Simple Storage Service (S3).

The demo can also run [without a separate server](#without-a-separate-server), so that each product stores its own data in the bucket. To move off the legacy, separately installed Chronicle, see [legacy-v1/README.md](legacy-v1/README.md).

## Quick start

1. Install Docker with Docker Compose 2.24 or later, on macOS or Linux, amd64 or arm64. Give Docker at least 4 GB of memory. Allow network access to Docker Hub, `ghcr.io`, GitHub, and CRAN.
2. Put a license file for each product in `licenses/` (see [licenses/README.md](licenses/README.md)). Workbench session data needs the Monitoring feature in the Workbench license.
3. Start everything, with the separate Chronicle server:

   ```sh
   sh scripts/start.sh
   ```

   Or start it [without a separate server](#without-a-separate-server):

   ```sh
   sh scripts/start.sh --no-server
   ```

   The remaining steps are the same for both. The first start pulls the images and takes several minutes. When it finishes, it prints the URLs and logins.
4. Sign in to Workbench A at http://localhost:8787 and Workbench B at http://127.0.0.1:8788 as `demo` with the password `chronicle-demo`. Use `127.0.0.1` for Workbench B, because browsers share cookies between ports on the same host name, and signing in to both servers at `localhost` signs you out of the first one. Start an RStudio Pro session on each, and install a package in one of them:

   ```r
   install.packages("jsonlite")
   ```

   The package downloads from the demo Package Manager, which gives Package Manager data to send. In a Positron Pro session, R first asks two questions about a personal library. Answer `yes` to both, or nothing downloads.
5. Wait a minute, then check that data from every product has reached the bucket:

   ```sh
   sh scripts/check-data.sh
   ```

   You can also browse the files at http://localhost:8888/buckets/chronicle-v2/ in a web browser.
6. Publish the usage report and the Connect and Workbench dashboards to Connect:

   ```sh
   sh scripts/publish-reports.sh
   ```

   The first run takes about a minute. The script prints a URL for each dashboard. Sign in to Connect at http://localhost:3939 as `admin` with the password `chronicle-demo`, and open each dashboard. The dashboards have no data to show until the next step, and the Connect dashboard displays a message about waiting at least 30 hours. You do not need to wait, because the next step prepares the data immediately. Publishing and opening the dashboards now gives Connect deployments and content hits to report.
7. Wait a minute, then curate today's data, which prepares it for the reports. Without this command, the server does it the next day:

   ```sh
   sh scripts/refine.sh
   ```

   Reload the dashboards. The usage report shows active users, content hits, and content deployments for Connect, and active users and sessions for Workbench. It counts `demo` as two active Workbench users, because `demo` has a different user ID on each Workbench server. The Workbench dashboard counts `demo` once.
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

- Each product runs in its own container, which stands in for a separate host. Its built-in Chronicle runs as an agent only.
- The Chronicle server also runs in its own container.
- SeaweedFS, an S3-compatible store, stands in for Amazon S3.
- Two Workbench servers stand in for two departments. The value in parentheses is the `Environment` setting of each product server (see [Data per department](#data-per-department)).

With `--no-server`, there is no Chronicle server container. The built-in Chronicle of each product runs as both agent and server, and writes directly to the bucket.

## Demo shortcuts

The demo makes some choices to stay small and show data quickly. Each item says what to do in production instead:

- Server layout: The demo runs a separate Chronicle server unless you use `--no-server`. In production, first consider configuring the Chronicle on every host to write to the same [shared file system](https://docs.posit.co/chronicle/appendix/library/shared-filesystem.html) or [S3 bucket](https://docs.posit.co/chronicle/appendix/library/aws-s3.html), with [no separate server](#without-a-separate-server). If shared storage does not suit your site, run [one server](https://docs.posit.co/chronicle/appendix/library/server-agent.html) on a product host or a container platform.
- Raw data: `check-data.sh` reads `private/` and `hourly/`. Chronicle uses [these directories](https://docs.posit.co/chronicle/appendix/library/chronicle-data.html) internally, so do not read them directly. To check that data arrives, run `chronicle status`. For reporting, use `curated/` or `daily/`.
- Early curation: `refine.sh` runs an undocumented command. Let the server prepare the data each day.
- Test objects: `check-s3.sh` writes test objects to the Chronicle bucket. Only Chronicle should write to a production bucket.
- Scrape intervals: The demo collects data every 10 seconds. Leave the [intervals](#connect) at their defaults.
- Credentials: The demo uses fixed passwords and S3 keys, and the [interactive example](#interactively-in-workbench) sets keys in the R session. On AWS, use [IAM roles](https://docs.posit.co/chronicle/appendix/library/aws-s3.html#configure-aws-credentials).
- Network access: The agents send over plain HTTP, and the S3 file browser has no login. Use HTTPS with certificate verification, and restrict access to the [Connect metrics port](https://docs.posit.co/connect/admin/operational-metrics/), 3232, which needs no login.
- Dashboard access: Anyone who can sign in to Connect can open the published dashboards, which list individual users. Limit them to the people who need them.

## Versions

The [.env](.env) file sets every version:

| Variable | Default | What it sets |
|---|---|---|
| `CONNECT_VERSION` | 2026.12.0 | the `posit/connect` image |
| `WORKBENCH_VERSION` | 2026.12.1 | the `posit/workbench` image, for both Workbench servers |
| `PACKAGE_MANAGER_VERSION` | 2026.12.0 | the `posit/package-manager` image |
| `CHRONICLE_SERVER_VERSION` | 1.11.3 | the `ghcr.io/posit-dev/chronicle` server image |
| `SEAWEEDFS_VERSION` | 4.57 | the S3 stand-in |
| `AWS_CLI_VERSION` | 2.43.7 | the AWS CLI that the scripts use |
| `R_VERSION` | 4.6.2 | the `rocker/r-ver` image that runs the usage report |
| `CHRONICLE_REPORTS_VERSION` | 1.2.0 | the chronicle.reports package |

Edit `.env`, or override a value for one run:

```sh
WORKBENCH_VERSION=2026.10.1 sh scripts/start.sh
```

Each product release bundles one version of Chronicle, and its agent runs that version. Of the default releases, Connect bundles Chronicle 1.11.2, Workbench bundles 1.10.0, and Package Manager bundles 1.11.1. Connect and Workbench include Chronicle from 2026.06, and Package Manager from 2026.09. Chronicle 2026.06.1 is older than 1.2.0, because Chronicle version numbers went from 2026.06.1 to 1.x.

Two products need an extra setting before 2026.11:

- Connect needs the setting in [Connect before 2026.11](#connect-before-202611). `scripts/start.sh` stops with an error until you add it.
- Workbench needs the line in [Session events and LogOTLPEndpoint](#session-events-and-logotlpendpoint), which the demo files already include.

## Scripts

`sh scripts/start.sh` always starts clean: it removes the containers and data of any earlier run, including a run of the legacy setup. Starts after the first take about 30 seconds. With `--no-server`, it starts the demo [without a separate server](#without-a-separate-server), and the other scripts use that layout until you run `start.sh` without the option. When the script finishes, it prints the logins:

```text
  Service               URL                                          Login
  Connect               http://localhost:3939                        admin / chronicle-demo
  Workbench A (dept-a)  http://localhost:8787                        demo / chronicle-demo
  Workbench B (dept-b)  http://127.0.0.1:8788                        demo / chronicle-demo
  Package Manager       http://localhost:4242                        none
  S3 file browser       http://localhost:8888/buckets/chronicle-v2/  none
```

Docker publishes the ports on `127.0.0.1` only. The API key of the Connect administrator is in `.state/connect-admin-key`.

`sh scripts/stop.sh` stops everything and removes its data. It keeps the R packages that the usage report installs, which are in the `chronicle-demo_report-library-<R version>` Docker volume. To remove that volume too, use `docker volume rm`.

These scripts check a running setup, and each exits with an error when its check fails:

- `sh scripts/check-data.sh` copies `private/` and `hourly/` from the bucket and prints the metrics, hosts, and `Environment` values it finds. It passes once data has arrived from all three products, from both Workbench servers, and for all three `Environment` values.
- `sh scripts/check-data.sh --host workbench-b --env dept-b --metric pwb_` checks the data of one host.
- `sh scripts/check-server.sh` runs `chronicle status` in the server, which shows where the server stores data and which hosts send to it. Without a separate server, it runs in every product.
- `sh scripts/check-s3.sh` checks that the store supports what the server needs, including conditional writes.

Shortly after 06:00 Coordinated Universal Time (UTC), the server prepares the data of the previous day for the reports. It aggregates the hourly files into daily files in `daily/`, then curates the daily files into report datasets in `curated/`. [Data Management](https://docs.posit.co/chronicle/appendix/library/chronicle-data.html) describes both steps. `refine.sh` runs them immediately for one day:

```sh
sh scripts/refine.sh              # today (UTC), including the current hour
sh scripts/refine.sh 2026-12-14   # a given day
```

`refine.sh` runs `chronicle restructure` in the server, or in every product without a separate server. Chronicle does not document this command. Use it only in the demo. If you run it for today and then create more data, run it again, because the server does not aggregate a day that already has daily files.

To apply an edited product configuration file, run `sh scripts/compose.sh restart <service>`. `scripts/compose.sh` runs `docker compose` with the settings the other scripts use.

## The Chronicle server

The server runs the `ghcr.io/posit-dev/chronicle` image. Since Chronicle 1.11.0, that image runs a server with its agent turned off. The server listens on port 5252. These environment variables in [compose.yaml](compose.yaml) switch its storage from local disk to S3:

```sh
CHRONICLE_LOCALSTORAGE_ENABLED=false
CHRONICLE_S3STORAGE_ENABLED=true
CHRONICLE_S3STORAGE_BUCKET=chronicle-v2
CHRONICLE_S3STORAGE_REGION=us-east-1
CHRONICLE_S3STORAGE_ENDPOINT=http://s3:8333
```

- Only the local S3 stand-in needs `CHRONICLE_S3STORAGE_ENDPOINT`. Leave it out on Amazon S3.
- The other [S3Storage settings](https://docs.posit.co/chronicle/appendix/library/advanced-configuration.html#s3storage), such as `CHRONICLE_S3STORAGE_PREFIX`, work the same way. Set `CHRONICLE_S3STORAGE_SERVERSIDEENCRYPTION=aws:kms` and `CHRONICLE_S3STORAGE_KMSKEYID` only if the bucket policy denies uploads that do not request encryption.
- The S3 credentials come from `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`. On AWS, give the server an Identity and Access Management (IAM) role instead.
- The server keeps its server identifier (ID) in `/var/lib/posit-chronicle`. Keep that directory on persistent storage that user and group 1000 can write to, as the demo does with a named volume. Otherwise each restart gets a new server ID and loses up to the current hour of data.

The product hosts need only network access to port 5252 on the server. Only the server and whoever runs the usage report need access to the bucket.

For TLS between the agents and the server, see [Separate Agent and Server Deployment](https://docs.posit.co/chronicle/appendix/library/server-agent.html). By default, the agent does not verify the certificate of the server, and that page describes how to turn verification on. The demo sends over plain HTTP and does not test TLS.

With a separate server, you choose its Chronicle version independently of the product releases. Content types on Connect content hits need server version 1.7.0 or later and a Connect release that sends them, such as 2026.11.1. The S3 encryption settings need server version 1.9.0 or later.

The same image runs on any container platform, and the `posit-chronicle` Helm chart (0.6.0 and later) deploys it on Kubernetes. If your hosts cannot pull from `ghcr.io`, mirror the image into a private registry.

The server can also run on one of the product hosts, as the [public docs](https://docs.posit.co/chronicle/appendix/library/server-agent.html) describe, with the Chronicle version that product bundles. From Connect 2026.11, Connect stops Chronicle if its agent is turned off, so a Connect host that runs the server keeps its agent on. The demo does not run this layout.

## Without a separate server

With `sh scripts/start.sh --no-server`, the built-in Chronicle of each product runs its own server beside its agent and stores its data in the bucket. The reports still show all products together. Compared with a separate server:

- You run one fewer service.
- Every product host needs credentials that can write to and delete from the bucket.
- Each server runs the Chronicle version that its product bundles.

Only the default versions in [.env](.env) are tested in the demo setup with this layout.

The [no-server/compose.yaml](no-server/compose.yaml) file leaves out the `chronicle-server` container and replaces the `chronicle-local.gcfg` file of each product. In the replacement files, such as [no-server/config/connect/chronicle-local.gcfg](no-server/config/connect/chronicle-local.gcfg), these sections take the place of the `[Server]` section shown in [Product settings](#product-settings):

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

- Leave out `Address` under `[Server]`, so that the agent sends to the server in its own product.
- Leave out `Endpoint` on Amazon S3, as with the separate server.
- Keep the other product settings the same, including `LocalStorageEnabled = true` for Connect.
- Give each product host the [permissions](#permissions) of the Chronicle server. The demo sets `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` on each product container. On AWS, use an IAM role instead.
- On a container platform, keep the directory that has the server ID on persistent storage: `/etc/rstudio-connect/chronicle/` for Connect, `/var/lib/rstudio-server/` for Workbench, and `/etc/rstudio-pm/chronicle/` for Package Manager.

## Storage

A one-shot container, `s3-setup`, creates the `chronicle-v2` bucket in [SeaweedFS](https://github.com/seaweedfs/seaweedfs) and applies its lifecycle rules.

### Bucket settings for Amazon S3

Use a new, empty bucket that no other service uses. Block public access and use default encryption. Do not turn on object lock, because Chronicle deletes and rewrites files, and you cannot turn object lock off later. Versioning is optional. If you turn it on, add a rule that expires noncurrent versions after a few days.

The Chronicle retention settings apply only to local storage, so on S3 the lifecycle rules of the bucket decide how long it keeps data. The [config/s3/lifecycle.json](config/s3/lifecycle.json) file sets these rules for the demo:

- `hourly/` and `private/`: 7 days
- `daily/` and `curated/`: 400 days, about 13 months

The usage report reads 12 months of daily data. If you set `CHRONICLE_S3STORAGE_PREFIX`, put that prefix in front of the path in each lifecycle rule.

### Permissions

The Chronicle server and the usage report need different permissions:

- The Chronicle server needs `s3:ListBucket` on the bucket, and `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject`, and `s3:AbortMultipartUpload` on its objects. If the bucket uses a Key Management Service (KMS) key, the server also needs `kms:GenerateDataKey` and `kms:Decrypt`. See [AWS S3 storage](https://docs.posit.co/chronicle/appendix/library/aws-s3.html).
- Whoever runs the usage report needs only `s3:ListBucket` and `s3:GetObject`, plus `kms:Decrypt` if the bucket uses a KMS key.

The demo has one identity for the server and one for the report, in [config/s3/identities.json](config/s3/identities.json).

### Commands

`scripts/aws.sh` runs the AWS CLI against the local store, so it takes the same arguments you use with Amazon S3. With `--as reports`, it uses the read-only identity.

| In the demo | On Amazon S3 |
|---|---|
| `sh scripts/aws.sh s3 ls s3://chronicle-v2/daily/ --recursive` | `aws s3 ls s3://<bucket>/daily/ --recursive` |
| `sh scripts/aws.sh s3api get-bucket-lifecycle-configuration --bucket chronicle-v2` | `aws s3api get-bucket-lifecycle-configuration --bucket <bucket>` |
| set up by `s3-setup` | `aws s3api put-bucket-lifecycle-configuration --bucket <bucket> --lifecycle-configuration file://config/s3/lifecycle.json` |
| `sh scripts/aws.sh --as reports s3 ls s3://chronicle-v2/` | the same command with the credentials of the report reader |

## Product settings

Each product server has its own folder in [config/](config/), just as each real host has its own configuration files. On every start, the container adds the `additions` file from that folder to the product configuration file, then installs the other files in the folder.

Each product needs two changes: turn on its built-in Chronicle, and give Chronicle a `chronicle-local.gcfg` file that makes it an agent only.

### Connect

The [config/connect/additions.gcfg](config/connect/additions.gcfg) file adds these settings to `rstudio-connect.gcfg`:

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

The [config/connect/chronicle-local.gcfg](config/connect/chronicle-local.gcfg) file goes in `/etc/rstudio-connect/chronicle/`, and the `posit-chronicle` user owns it. It has these settings:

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

The demo shortens the scrape intervals to the minimum, 10 seconds, so data appears quickly. Leave both intervals out in production.

#### Connect before 2026.11

Connect releases before 2026.11 stop Chronicle if it runs as an agent only. Connect itself keeps running, and logs only `Failed to start Chronicle: Chronicle failed to become ready: timeout waiting for Chronicle socket`.

On those releases, set `Enabled = true` under `[Server]` and keep `Address`. Chronicle then also runs an idle local server, and the agent still sends everything to `Address`. `Enabled = true` also works on 2026.11 and later, so one setting can cover a mix of releases.

| Connect | Bundled Chronicle | `[Server] Enabled` |
|---|---|---|
| 2026.06.0 to 2026.08.1 | 2026.06.1 | `true` |
| 2026.09.0 | 1.2.4 | `true` |
| 2026.10.0 | 1.3.0 | `true` |
| 2026.11.0 and later | 1.6.0 and later | `false` |

Tests covered both settings on Connect 2026.06.1, 2026.07.0, 2026.08.1, 2026.09.0, 2026.10.0, and 2026.11.0. The `false` setting was also tested on 2026.12.0.

### Workbench

The [config/workbench-a/additions.conf](config/workbench-a/additions.conf) file adds these settings to `/etc/rstudio/rserver.conf`:

```ini
chronicle-enabled=1
metrics-enabled=1
workbench-api-admin-enabled=1
otel-enabled=1
otel-logs-enabled=1
otel-logs-endpoint=http://127.0.0.1:5959/v1/logs
```

The [Workbench Chronicle docs](https://docs.posit.co/ide/server-pro/admin/auditing_and_monitoring/chronicle.html) explain these settings. The `otel-*` lines send session events, which need the Monitoring feature in the Workbench license.

The `chronicle-local.gcfg` file goes in `/etc/rstudio/`. It has the same settings as the Connect file, with `[Workbench]` in place of `[Connect]`, and one more line under `[Workbench]`:

```ini
LogOTLPEndpoint = 127.0.0.1:5959
```

Workbench A and Workbench B differ only in `Environment`. If Workbench runs on more than one server node, every node needs these settings.

#### Session events and LogOTLPEndpoint

Workbench copies the `otel-logs-endpoint` URL into the configuration it generates for Chronicle. In releases before 2026.11, the bundled Chronicle, 2026.06.1, then stops its collector with the error `too many colons in address`, and no Workbench data reaches the server. The `LogOTLPEndpoint` line replaces the copied URL. On 2026.11 and later, the line is harmless.

Keep the full URL, with `/v1/logs`, in `otel-logs-endpoint`. Do not move the URL to `otel-endpoint`, because Workbench 2026.10 and later then loses session events.

Tests of these settings covered Workbench 2026.06.0, 2026.07.1, 2026.08.2, 2026.09.0, 2026.10.1, 2026.11.1, and 2026.12.1. On each, Chronicle ran and the events of a new session reached the server.

### Package Manager

The [config/package-manager/additions.gcfg](config/package-manager/additions.gcfg) file adds these settings to `rstudio-pm.gcfg`:

```ini
[Chronicle]
Enabled = true

[Metrics]
Enabled = true
```

The `chronicle-local.gcfg` file goes in `/etc/rstudio-pm/chronicle/`, with `Environment = "shared"` and the same `[Server]` section. Package Manager sends data only when someone downloads packages.

### Settings to leave out

Chronicle stops at startup if its configuration has a key it does not recognize. Under `[Server]`, set no keys other than `Enabled`, `Address`, and, if you use TLS, `SkipTLSVerify`. Every version bundled since the 2026.06 product releases recognizes these three. Tests of `SkipTLSVerify` covered the Chronicle bundled in Workbench 2026.06.0 (2026.06.1) and Package Manager 2026.09.0 (1.2.0).

Leave out `ProductID`. Products before 2026.11 bundle a Chronicle that does not recognize it. On 2026.11 and later, check whether the product already writes one into the configuration it generates: `/etc/rstudio-connect/chronicle/` for Connect, and `/var/lib/rstudio-server/` for Workbench.

## Data per department

Set [`[Agent] Environment`](https://docs.posit.co/chronicle/appendix/library/advanced-configuration.html#environment) on every product server to the department that server belongs to. In the demo, Workbench A sends `dept-a` and Workbench B sends `dept-b`, and the two are otherwise identical. Product servers that send to the same Chronicle server also need different host names.

The Connect and Workbench dashboards in chronicle.reports can filter by environment. The usage report and its JSON count all servers together.

## Usage report

The [chronicle.reports](https://github.com/posit-dev/chronicle-reports) package reads the curated data. Its README describes the dashboards, the JSON export, and what the report contains. Before running a report, give it data: start a few R sessions on each Workbench server, install a package, and run `sh scripts/refine.sh`.

### Published on Connect

`sh scripts/publish-reports.sh` deploys the usage report, the Connect dashboard, and the Workbench dashboard, and prints the URL of each. They come from the chronicle.reports release that `CHRONICLE_REPORTS_VERSION` sets, and they read the bucket with the read-only report credentials. Running the script again redeploys the same three content items. Connect installs their R packages from the demo Package Manager, so the installs appear in the Package Manager data.

The usage report has a Download data (JSON) button, which saves the same JSON that `run-report.sh` writes.

On your own Connect server, publish the dashboards as the [chronicle.reports README](https://github.com/posit-dev/chronicle-reports#publishing-to-posit-connect) describes, with `CHRONICLE_BASE_PATH` set to the bucket path. On AWS, the dashboards can use the [Connect AWS integration](https://docs.posit.co/connect/admin/chronicle/#granting-content-access-to-chronicle-data) instead of keys.

### As a scheduled R script

The JSON export needs only R and read access to the bucket, so it can run on a schedule on any machine.

```sh
sh scripts/run-report.sh
```

While the setup is running, this command runs [scripts/usage-report.R](scripts/usage-report.R) in a plain R container with the read-only identity. It writes `reports/chronicle-usage.json`. The first run also installs packages, and takes under a minute. The JSON does not identify users, content, hosts, or environments, so you can share it, for example with Posit.

`sh scripts/check-report.sh` runs the report, then checks that the JSON parses and that the curated data has both departments. With `--sessions`, it also checks that both departments have session data.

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

Before Posit built Chronicle into Connect and Workbench, sites installed it separately, as the `posit-chronicle` server and `posit-chronicle-agent` packages. That setup is legacy. If you still run it, use [legacy-v1/README.md](legacy-v1/README.md) to start that setup in Docker and rehearse moving it to the setup above, one step at a time.

## Future work

- Automated tests that run these scripts in CI
- TLS between the agents and the server, with a local certificate authority
- Kubernetes examples that run
