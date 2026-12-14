# Chronicle setup example

This repository runs Posit Team, meaning Posit Connect, Posit Workbench and Posit Package Manager, on Docker Compose, with Chronicle collecting usage data from all of them. It shows the [Separate Agent and Server Deployment](https://docs.posit.co/chronicle/appendix/library/server-agent.html): the Chronicle agent built into each product sends its data to one Chronicle server, which stores it in S3.

The default setup, where each product runs its own Chronicle server beside its agent, is fully supported and is the simplest choice for many sites. This repository shows the other layout, for sites that want all usage data in one place. It also shows how to move off the legacy, separately installed Chronicle.

## Quick start

1. Install Docker with Docker Compose 2.24 or later, and give Docker at least 4 GB of memory.
2. Put a license file for each product in `licenses/`: `connect.lic`, `workbench.lic` and `package-manager.lic`.
3. Start everything:

   ```sh
   sh scripts/start.sh
   ```

   The first start pulls the images and takes several minutes. When it finishes, it prints the URLs and logins.
4. Sign into Workbench A at http://localhost:8787 and Workbench B at http://localhost:8788 as `demo` with the password `chronicle-demo`. Start an R session on each, and install a package in one of them:

   ```r
   install.packages("jsonlite")
   ```

   The package comes from the demo's Package Manager, so Package Manager sends data too.
5. Wait a minute, then check that data from every product has reached the bucket:

   ```sh
   sh scripts/check-data.sh
   ```

   The files are also at http://localhost:8888/buckets/chronicle-v2/.
6. Curate today's data now, rather than the next day, and write the usage report to `reports/chronicle-usage.json`:

   ```sh
   sh scripts/refine.sh
   sh scripts/run-report.sh
   ```

   The report says Connect's content datasets aren't found, because no content has been published on Connect. Its content hits and deployments are then empty. To open the report's dashboards in Workbench, see [Interactively in Workbench](#interactively-in-workbench).
7. Stop everything and remove its data:

   ```sh
   sh scripts/stop.sh
   ```

The rest of this README explains each part.

## The setup

```
Connect (dept-a) ───────── built-in Chronicle agent ──┐
Workbench A (dept-a) ───── built-in Chronicle agent ──┤
Workbench B (dept-b) ───── built-in Chronicle agent ──┼──HTTP──> Chronicle server ──> SeaweedFS bucket
Package Manager (shared) ─ built-in Chronicle agent ──┘           (own container)       (stands in for S3)
```

- Each product runs in its own container, as it would on its own host. Its built-in Chronicle runs as an agent only.
- The Chronicle server runs in its own container, standing in for its own host. It can equally run on one of the product hosts (see "Running the server on a product host").
- SeaweedFS, an S3-compatible store, stands in for Amazon S3.
- Two Workbench servers stand for two departments. The value in parentheses is each server's `Environment` setting, which keeps the departments' data apart (see "Data per department").

## Prerequisites

- Docker with Docker Compose 2.24 or later, on macOS or Linux, amd64 or arm64. Give Docker at least 4 GB of memory. The demo uses about 2.6 GB once sessions are running and Package Manager has synced CRAN.
- A license file for each product, in `licenses/`. See [licenses/README.md](licenses/README.md). Workbench session data needs the Monitoring feature in the Workbench license.
- Network access to Docker Hub, `ghcr.io`, GitHub and CRAN.

The scripts are POSIX shell and need nothing else installed.

## Versions

Every version lives in [.env](.env):

| Variable | Default | What it sets |
|---|---|---|
| `CONNECT_VERSION` | 2026.11.1 | the `posit/connect` image |
| `WORKBENCH_VERSION` | 2026.11.1 | the `posit/workbench` image, for both Workbench servers |
| `PACKAGE_MANAGER_VERSION` | 2026.11.2 | the `posit/package-manager` image |
| `CHRONICLE_SERVER_VERSION` | 1.11.1 | the `ghcr.io/posit-dev/chronicle` server image |
| `SEAWEEDFS_VERSION` | 4.57 | the S3 stand-in |
| `AWS_CLI_VERSION` | 2.43.7 | the AWS CLI used by the scripts |
| `R_VERSION` | 4.6.2 | the `rocker/r-ver` image that runs the usage report |
| `CHRONICLE_REPORTS_VERSION` | 1.2.0 | the chronicle.reports R package |

Edit `.env`, or override a value for one run:

```sh
WORKBENCH_VERSION=2026.10.1 sh scripts/start.sh
```

For Connect before 2026.11, first make the change in [Connect before 2026.11](#connect-before-202611). `scripts/start.sh` stops with an error until you do.

Each product release bundles a particular Chronicle version, and that version is the agent's. The server's version is whatever `CHRONICLE_SERVER_VERSION` sets. For the defaults:

| Product release | Bundled Chronicle |
|---|---|
| Connect 2026.11.1 | 1.6.0 |
| Workbench 2026.11.1 | 1.6.0 |
| Package Manager 2026.11.2 | 1.6.0 |

The products include Chronicle from Connect and Workbench 2026.06 and Package Manager 2026.09.

## Start and stop

```sh
sh scripts/start.sh
```

The first start pulls the images and takes several minutes. Later starts take about 30 seconds. The script always starts clean: it removes the containers and data of any earlier run. When it finishes, it prints the logins:

```
  Service               URL                                          Login
  Connect               http://localhost:3939                        admin / chronicle-demo
  Workbench A (dept-a)  http://localhost:8787                        demo / chronicle-demo
  Workbench B (dept-b)  http://localhost:8788                        demo / chronicle-demo
  Package Manager       http://localhost:4242                        none
  S3 file browser       http://localhost:8888/buckets/chronicle-v2/  none
```

- Connect's administrator has an API key in `.state/connect-admin-key`.
- Workbench's R sessions install packages from the demo's Package Manager, so package installs show up in Package Manager's Chronicle data.
- The ports are published on `127.0.0.1` only. If one is already in use, `start.sh` stops with Docker's "address already in use" error.

To stop everything and remove its data:

```sh
sh scripts/stop.sh
```

It keeps the R packages the usage report installs, in the `chronicle-example_report-library-<R version>` Docker volume, so the next report doesn't install them again. Remove that with `docker volume rm`.

## The Chronicle server

The server runs the `ghcr.io/posit-dev/chronicle` image, which since Chronicle 1.11.0 is a server with its agent turned off. It listens on port 5252. The image's configuration file stores data on local disk, and these environment variables in [compose.yaml](compose.yaml) switch it to S3:

```
CHRONICLE_LOCALSTORAGE_ENABLED=false
CHRONICLE_S3STORAGE_ENABLED=true
CHRONICLE_S3STORAGE_BUCKET=chronicle-v2
CHRONICLE_S3STORAGE_REGION=us-east-1
CHRONICLE_S3STORAGE_ENDPOINT=http://s3:8333
```

- `CHRONICLE_S3STORAGE_ENDPOINT` is needed only for the local S3 stand-in. Leave it out on Amazon S3.
- The S3 credentials come from the standard `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` variables. On AWS, use the server's IAM role instead.
- Optional variables:
  - `CHRONICLE_S3STORAGE_PREFIX` puts all data under a prefix in the bucket.
  - `CHRONICLE_S3STORAGE_SERVERSIDEENCRYPTION=aws:kms` and `CHRONICLE_S3STORAGE_KMSKEYID=<key ARN>` request KMS encryption on every write. Set them only if the bucket policy denies uploads that don't request encryption. Otherwise S3 applies the bucket's default encryption.

The server keeps one thing on its own disk: its server ID, in `/var/lib/posit-chronicle`. The demo keeps that directory on a named volume. Without persistent storage there, each restart gets a new server ID and loses up to the current hour of data. Any persistent volume writable by user and group 1000, which the image runs as, works, such as a network file system on a container platform.

The agents do not queue data or resend it after a failed send. Data an agent collects while the server is down or unreachable is lost, so keep restarts short and alert on the server's health. The agent has no setting that changes this.

The product hosts need only network access to the server's port. They never get bucket credentials. Only the server and whoever runs the usage report need access to the bucket.

The demo's agents send over plain HTTP. If a load balancer in front of the server terminates TLS, set `Address` to the load balancer's `https://` URL. The agent skips verifying the server's certificate unless `chronicle-local.gcfg` sets `SkipTLSVerify = false` under `[Server]`, so set that once the product hosts trust the certificate. The demo does not test TLS.

A separate server runs a Chronicle version you choose, apart from product releases. Some features depend only on the server's version, such as the S3 encryption settings (1.9.0). Content types on Connect content hits need a 1.7.0 or later server and a Connect release that includes the content type in its hit events, as Connect 2026.11.1 does.

The same image runs on any container platform, and the `posit-chronicle` Helm chart (0.6.0 and later) deploys it on Kubernetes. If your hosts can't pull from `ghcr.io`, mirror the image into a private registry.

### Running the server on a product host

The server can equally run on one of the product hosts, as the [public docs](https://docs.posit.co/chronicle/appendix/library/server-agent.html) describe. The server's version is then the one that product bundles. From Connect 2026.11, Connect stops Chronicle if its agent is turned off, so a Connect host that also runs the central server keeps its agent on and adds this to its `chronicle-local.gcfg`:

```ini
[HTTP]
Listen = ":5252"
```

That server also needs S3 storage settings, which this README shows only as the separate server's environment variables. The demo does not run this layout.

## Storage

The demo uses [SeaweedFS](https://github.com/seaweedfs/seaweedfs) as its S3-compatible store. A one-shot container, `s3-setup`, creates the bucket and its lifecycle rules.

### Bucket settings for Amazon S3

Use a new, empty bucket that no other service uses. Block public access and use default encryption. Don't use object lock, because it can't be turned off later, and Chronicle deletes and rewrites files as it compacts data. Versioning is optional. If it's on, add a rule that expires noncurrent versions after a few days, because compaction creates many of them.

Use lifecycle rules by prefix, because Chronicle's own retention settings apply only to local storage. On S3, the bucket's rules decide what's kept. [config/s3/lifecycle.json](config/s3/lifecycle.json) has the demo's rules:

- `hourly/` and `private/`: 7 days.
- `daily/` and `curated/`: 400 days, about 13 months. The usage report reads daily data for content deployments across 12 months. Keep data longer if you need older numbers.

With `CHRONICLE_S3STORAGE_PREFIX` set, put the prefix in front of each path.

### Permissions

The Chronicle server needs:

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

`scripts/aws.sh` runs the AWS CLI against the local store. It takes the same arguments you would use with Amazon S3, because it sets the endpoint itself. With `--as reports`, it uses the read-only identity.

| In the demo | On Amazon S3 |
|---|---|
| `sh scripts/aws.sh s3 ls s3://chronicle-v2/private/ --recursive` | `aws s3 ls s3://<bucket>/private/ --recursive` |
| `sh scripts/aws.sh s3api get-bucket-lifecycle-configuration --bucket chronicle-v2` | `aws s3api get-bucket-lifecycle-configuration --bucket <bucket>` |
| set up by `s3-setup` | `aws s3api put-bucket-lifecycle-configuration --bucket <bucket> --lifecycle-configuration file://config/s3/lifecycle.json` |
| `sh scripts/aws.sh --as reports s3 ls s3://chronicle-v2/` | the same command with the report reader's credentials |

`sh scripts/check-s3.sh` checks that the store supports what the server needs, including the conditional writes its lock between servers uses.

You can also browse the bucket at http://localhost:8888/buckets/chronicle-v2/.

## Product settings

Each server has its own folder in [config/](config/), as each real host has its own files. On every start, the container adds the folder's `additions` file to the product's own configuration file and installs its other files, so editing a file and running `sh scripts/compose.sh restart <service>` applies it. `scripts/compose.sh` runs `docker compose` with the settings the other scripts use. Each product needs two changes: turn on its built-in Chronicle, and give Chronicle a `chronicle-local.gcfg` that makes it an agent only.

### Connect

[config/connect/additions.gcfg](config/connect/additions.gcfg), added to `rstudio-connect.gcfg`:

```ini
[Metrics]
PrometheusListen = ":3232"

[OpenTelemetry]
Enabled = true

[Chronicle]
Enabled = true
LocalStorageEnabled = true
```

Connect won't start with Chronicle on and no `PrometheusListen`: Chronicle requires Prometheus metrics over a network address. From 2026.11, Connect won't start Chronicle without a storage backend enabled, even though an agent-only Chronicle never uses it, so keep `LocalStorageEnabled = true`.

[config/connect/chronicle-local.gcfg](config/connect/chronicle-local.gcfg), installed to `/etc/rstudio-connect/chronicle/` and owned by the `posit-chronicle` user:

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

The scrape intervals are shortened to 10 seconds, the minimum, so data appears quickly in the demo. Leave them out in production.

#### Connect before 2026.11

Connect releases before 2026.11 stop a Chronicle that runs as an agent only. Connect waits 10 seconds for a socket that Chronicle creates only when its server runs, then stops Chronicle and logs "Failed to start Chronicle: Chronicle failed to become ready: timeout waiting for Chronicle socket". Connect itself keeps running, so the only sign is in its log.

On those releases, set `Enabled = true` under `[Server]` and keep `Address`. Chronicle then runs an idle local server that creates the socket, and the agent still sends everything to `Address`. `scripts/start.sh` stops with an error when `CONNECT_VERSION` needs this and the file still has `Enabled = false`.

| Connect | Bundled Chronicle | `[Server] Enabled` |
|---|---|---|
| 2026.06.0 to 2026.08.1 | 2026.06.1 | `true` |
| 2026.09.0 | 1.2.4 | `true` |
| 2026.10.0 | 1.3.0 | `true` |
| 2026.11.0 and later | 1.6.0 and later | `false` |

`Enabled = true` also works on 2026.11 and later, so one setting can cover a mix of Connect releases. Both settings were tested on 2026.06.1, 2026.07.0, 2026.08.1, 2026.09.0, 2026.10.0 and 2026.11.0.

### Workbench

[config/workbench-a/additions.conf](config/workbench-a/additions.conf), added to `/etc/rstudio/rserver.conf`:

```
chronicle-enabled=1
metrics-enabled=1
workbench-api-admin-enabled=1
otel-enabled=1
otel-logs-enabled=1
otel-logs-endpoint=http://127.0.0.1:5959/v1/logs
```

Workbench won't start Chronicle without `metrics-enabled=1`. With `workbench-api-admin-enabled=1`, Workbench gives Chronicle its own API token. You don't create one. The `otel-*` lines send session events to Chronicle. They need the Monitoring feature in the Workbench license.

`chronicle-local.gcfg` goes in `/etc/rstudio/`. Workbench links it into `/var/lib/rstudio-server`, beside the configuration it generates for Chronicle. It's the same as Connect's, with `[Workbench]` in place of `[Connect]` and one more line under `[Workbench]`:

```ini
LogOTLPEndpoint = 127.0.0.1:5959
```

Workbench A and Workbench B differ only in `Environment`.

On a Workbench server with more than one node, every node needs these settings. Chronicle runs on the Workbench server nodes, not on the compute nodes where sessions run.

#### Session events and LogOTLPEndpoint

`otel-logs-endpoint` is the URL Workbench sends session events to. Chronicle's `LogOTLPEndpoint` is the address it listens on, written as host and port. Workbench before 2026.11 copies the whole URL into the configuration it generates for Chronicle, and the Chronicle it bundles (2026.06.1) can't listen on a URL. Its collector stops with "failed to run collector ... too many colons in address", and no Workbench data reaches the server. The `LogOTLPEndpoint` line in `chronicle-local.gcfg` replaces the copied URL. Chronicle 1.6.0, bundled from 2026.11, accepts either form, so the line is harmless there.

Keep the full URL, with `/v1/logs`, in `otel-logs-endpoint`, because Workbench sends to it exactly as written. Don't move the URL to `otel-endpoint` and leave a host and port in `otel-logs-endpoint`. That works before 2026.10, but from 2026.10 `otel-logs-endpoint` takes precedence for session events, and they're lost.

These settings were tested on Workbench 2026.06.0, 2026.07.1, 2026.08.2, 2026.09.0, 2026.10.1 and 2026.11.1. On each, Chronicle ran and a new session's events reached the server.

### Package Manager

[config/package-manager/additions.gcfg](config/package-manager/additions.gcfg), added to `rstudio-pm.gcfg`:

```ini
[Chronicle]
Enabled = true

[Metrics]
Enabled = true
```

`chronicle-local.gcfg` goes in `/etc/rstudio-pm/chronicle/`, with `Environment = "shared"` and the same `[Server]` section. Package Manager sends data only when packages are downloaded.

### Settings to leave out

Chronicle stops at startup on a configuration key it doesn't recognize. Use `[Server] Enabled` and `Address`, which every bundled version since 2026.06 recognizes.

Leave `ProductID` out. Products before 2026.11 bundle a Chronicle that doesn't recognize it. On 2026.11 and later, check whether the product already writes one into the configuration it generates: `/etc/rstudio-connect/chronicle/` for Connect, `/var/lib/rstudio-server/` for Workbench.

## Data per department

`[Agent] Environment` in `chronicle-local.gcfg` is stored as the `environment` column of every dataset. Set it on every server to the department that server belongs to. In the demo, Workbench A sends `dept-a`, Workbench B sends `dept-b`, and the two are otherwise identical.

chronicle.reports' Connect and Workbench dashboards have an Environment filter. In the Workbench dashboard, Sessions > Overview shows the sessions started on each server apart: choose `dept-a` or `dept-b`, or All for both. The usage report and its JSON count all servers together. They don't split by environment.

Servers that send to one Chronicle server need distinct host names, because the agent adds the host name to everything it sends.

## Seeing it work

Within a minute of starting, the agents' data reaches the bucket.

- `sh scripts/check-data.sh` copies `private/` and `hourly/` from the bucket and prints the metrics, hosts and `Environment` values it finds. It passes once data has arrived from all three products, from both Workbench servers and for all three `Environment` values. Package Manager's data and the `shared` value appear after the first package install.
- `sh scripts/check-data.sh --host workbench-b --env dept-b --metric pwb_` checks one host's data.
- `sh scripts/check-server.sh` runs `chronicle status` in the server, which shows its storage and the hosts sending to it.

The server compacts each hour's data into `hourly/` a few minutes after the hour ends. It aggregates a day into `daily/` and `curated/`, where the reports read it, about 30 hours after the day starts (UTC). To do that now for today's data:

```sh
sh scripts/refine.sh              # today (UTC), including the current hour
sh scripts/refine.sh 2026-12-14   # a given day
```

## Usage report

The [chronicle.reports](https://github.com/posit-dev/chronicle-reports) R package reads the curated data. First give the report some data: sign into each Workbench server, start a few R sessions, install a package, and run `sh scripts/refine.sh`.

### As a scheduled R script

The JSON export needs only R and read access to the bucket, not a Posit product or a server, so it can run on a schedule on any machine.

```sh
sh scripts/run-report.sh
```

This runs [scripts/usage-report.R](scripts/usage-report.R) in a plain R container with the read-only identity, and writes `reports/chronicle-usage.json`. The first run takes under a minute, because it installs pak, chronicle.reports and its dependencies. Later runs take a few seconds, because `scripts/stop.sh` keeps the installed packages. The report still needs the setup running.

On any machine with R 4.2 or later and the AWS credentials of a read-only identity, run the same script:

```sh
Rscript usage-report.R s3://<bucket>/<prefix> chronicle-usage.json
```

To run it at 06:00 on the first day of each month, a crontab line:

```
0 6 1 * * cd /opt/chronicle-report && Rscript usage-report.R s3://<bucket> chronicle-usage-$(date +\%Y-\%m).json
```

`sh scripts/check-report.sh` runs the report and checks that the JSON parses and that the curated data has both departments. `sh scripts/check-report.sh --sessions` also checks both departments' session data.

### Interactively in Workbench

In an R session on Workbench A:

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

- If pak isn't installed, run `install.packages("pak")` first.
- `AWS_ENDPOINT_URL` points Arrow, which chronicle.reports uses to read S3, at the local store. On Amazon S3, leave it out, and the plain `s3://` path works.
- To host the dashboards on Connect, publish them with `CHRONICLE_BASE_PATH` set on the content to the bucket path. On AWS, chronicle.reports can use Connect's AWS integration for access to the bucket.

A fresh setup shows one partial month. To see what a full year looks like, run the dashboards against the package's sample data:

```r
chronicle.reports::chronicle_run_app("usage", chronicle.reports::chronicle_sample_data())
```

### What the report contains

- Monthly counts for the 12 months up to the day the report runs, by product ID, content type and IDE: active users, content hits, content deployments and Workbench sessions started.
- No user, content, host or environment identifiers, so the JSON can be shared, for example with Posit.
- The first complete month is the first full calendar month after the last server starts sending.

## Moving from the legacy Chronicle agent and server

Before Chronicle was built into Connect and Workbench, it was installed separately, as the `posit-chronicle` server and `posit-chronicle-agent` packages. That setup is legacy, and nobody should install it now. If you run it, [legacy-v1/README.md](legacy-v1/README.md) starts the legacy setup in Docker and walks through moving it to the setup above, one step at a time.

## Later

- Automated tests that run these scripts in CI.
- TLS between the agents and the server, with a local certificate authority.
- Kubernetes examples that run.
