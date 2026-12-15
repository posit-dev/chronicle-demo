# Moving from the legacy Chronicle agent and server

The separately installed Posit Chronicle server and agent are legacy. The Chronicle built into Posit products has completely replaced them, so do not install them. This folder exists only so that sites that still run them can rehearse moving off them.

This folder uses two terms that the rest of the repository does not:

- V1 is the separately installed `posit-chronicle` server and `posit-chronicle-agent` packages. Its last release is 2026.01.0.
- V2 is the Chronicle built into Posit Connect and Posit Workbench 2026.06 and later and into Posit Package Manager 2026.09 and later, sending to a separate Chronicle server. The [main README](../README.md) describes it without the V2 name.

Every product host must be on those versions before it can move to V2: Connect and Workbench 2026.06 or later, and Package Manager 2026.09 or later. The legacy setup starts on exactly those versions for that reason.

## The legacy setup

```text
Connect ────────── posit-chronicle-agent ──┐
Workbench A ────── posit-chronicle-agent ──┤
Workbench B ────── posit-chronicle-agent ──┼──HTTP──> V1 Chronicle server ──> Docker volume
Package Manager    (sends nothing)          ┘            (own container)
```

Start it with this command:

```sh
sh legacy-v1/scripts/start.sh
```

Like `scripts/start.sh`, it needs the license files in `licenses/`, starts clean, and prints the logins. It removes the containers and data of any earlier run of either setup, and the files a migration copied into `legacy-v1/state/`. Stop everything with `sh scripts/stop.sh`.

- The `V1_*` variables in `.env` set the versions. Connect and Workbench run 2026.06.0 and Package Manager runs 2026.09.0, each with its built-in Chronicle turned off ([config/](config/)). The V1 server and agent run 2026.01.0.
- The V1 server runs in its own container from `ghcr.io/rstudio/chronicle`, on port 5252, with local storage on the `chronicle-v1-data` Docker volume. Real V1 servers often use Amazon Simple Storage Service (S3) instead. The move leaves that bucket untouched.
- The setup installs the V1 agent from its package inside the Connect and Workbench containers, the way you install it beside the product on a virtual machine (VM). The containers have no systemd, so each one runs the agent in a restart loop, as its systemd unit does.
- Package Manager runs but sends nothing, because the V1 agent does not support it.
- The V1 agents leave `[Agent] Environment` unset, as V1 agents commonly do.

V1 needs keys that you make yourself, and `legacy-v1/scripts/create-agent-keys.sh` makes them during the start. Connect needs an API key with the Administrator role. Workbench needs a read-only admin token for the `posit-chronicle-agent` user, made with `rstudio-server generate-api-token admin 'Posit Chronicle Agent' posit-chronicle-agent --read-only`. V2 needs neither.

`sh legacy-v1/scripts/check-v1.sh` prints the status of the V1 server, which lists each host and when the server last heard from it. `sh legacy-v1/scripts/check-v1.sh --host workbench-a` passes when that host sent data in the last 3 minutes.

## The move

For each production server, upgrade to a supported version if needed, remove the V1 agent, add two configuration changes, and restart the product once. The move needs no new Posit products or licenses.

Two rules hold throughout:

- Each host sends to one Chronicle server at a time.
- The V1 and V2 servers run side by side only while hosts move.

Run each step below with `sh legacy-v1/scripts/migrate-step.sh <step>`. The section for each step says what the script does and what to run on a real host instead. Run the steps in order. Each one is safe to rerun.

### Step 1: Take inventory

```sh
sh legacy-v1/scripts/migrate-step.sh inventory
```

The script prints one row per server. Each row has the host name, the product version, and the Chronicle version the product bundles. It also shows whether the V1 agent is installed, the `Environment` of the V1 agent if it has one, and whether the server can reach `chronicle-server:5252`. Nothing can reach it until step 2.

For each real production server, collect these details:

- The product and its exact version
- The bundled Chronicle version: `/opt/rstudio-connect/ext/chronicle-<arch> version` on Connect, `/usr/lib/rstudio-server/bin/posit-chronicle version` on Workbench, and `/opt/rstudio-pm/bin/chronicle-<arch> version` on Package Manager
- Whether a V1 agent is installed: `systemctl status chronicle-agent` on a VM, or a `chronicle-agent` sidecar on Kubernetes
- The host name, which must be different on every server
- The network path to the address and port of the new server, and whether the network is IPv4, IPv6-only, or dual-stack
- The department the server belongs to, and whether it serves public, anonymous visitors

The script cannot show the last two details. A public server can use its own `Environment` value, so its usage stays apart from the internal use of the department.

Confirm that Connect and Workbench are 2026.06 or later and Package Manager is 2026.09 or later, and that the Workbench license includes the Monitoring feature. Choose the `Environment` value for each server. This rehearsal uses `dept-a` for Connect and Workbench A, `dept-b` for Workbench B, and `shared` for Package Manager.

On an IPv6-only network, move one host first as a test. The built-in Chronicle receives the events of the product on an IPv4 address.

### Step 2: Build the V2 server beside V1

```sh
sh legacy-v1/scripts/migrate-step.sh v2-server
```

The script starts the S3 stand-in, creates the `chronicle-v2` bucket, and starts the V2 server, leaving V1 running. It then runs `scripts/check-s3.sh` and `scripts/check-server.sh`. It also checks with `check-v1.sh --host` that Connect and both Workbench servers still send to V1, since nothing has changed for them yet. It exits with an error if any check fails.

V2 gets a new bucket rather than the V1 bucket. V2 does not read V1 data, and two Chronicle servers writing to the same storage can overwrite each other's files. A new bucket also leaves V1 untouched, so if the new server does not work, removing it and its bucket is the whole rollback.

On real hosts, the [main README](../README.md#the-chronicle-server) describes the server and its bucket. From the V1 side, these points apply:

- Build V2 as a separate deployment with its own host name and certificate, so nothing about the V1 server changes.
- If the V1 server runs as a container, V2 can run on the same kind of infrastructure. The image moves from `ghcr.io/rstudio/chronicle` to `ghcr.io/posit-dev/chronicle`, with a pinned tag.
- Do not copy the V1 bucket lifecycle rules without checking them against the list in the main README.
- A load balancer health check moves from `/metrics` on V1 to `/`.
- Before any host moves, check that `chronicle status` on the new server succeeds and lists the S3 bucket, that its log shows `server is using id`, and that the bucket is reachable.
- The V2 server is the production server from the start, so no host moves twice.

### Step 3: Move Connect

```sh
sh legacy-v1/scripts/migrate-step.sh connect
```

The script stops and removes the V1 agent, and copies the Connect settings from the main setup's [config/connect/](../config/connect/) into `legacy-v1/state/connect/`. It then restarts Connect and checks its log for Chronicle startup errors. Connect 2026.06 stops a Chronicle that runs as an agent only, so for Connect releases before 2026.11 the script also sets `[Server] Enabled = true` in `chronicle-local.gcfg`. The [main README](../README.md#connect-before-202611) explains why and lists the releases.

Within a minute, the Connect data reaches the V2 bucket with `environment` `dept-a`:

```sh
sh scripts/check-data.sh --host connect --env dept-a --metric connect_
```

On a VM, follow these steps:

1. Stop and remove the V1 agent, with its configuration file:

   ```sh
   sudo systemctl stop chronicle-agent
   sudo systemctl disable chronicle-agent
   sudo dnf remove posit-chronicle-agent    # or: sudo apt purge posit-chronicle-agent
   sudo rm -rf /etc/posit-chronicle-agent
   ```

   The agent configuration file, `/etc/posit-chronicle-agent/posit-chronicle-agent.gcfg`, holds the Connect API key that V1 needed, which has the Administrator role. Removing the package can leave the file behind: `apt remove` keeps it, and `dnf remove` keeps a changed copy as a `.rpmsave` file.

   Revoke the key too. In Connect, sign in as the owner of the key, open the API keys of that user, and delete the one the agent used. If anything else uses the same key, such as a person or an automation, give it a new key first. This rehearsal shows the risk, because its V1 agent uses the administrator's own key.

2. Add the [Connect settings](../README.md#connect) from the main README to `/etc/rstudio-connect/rstudio-connect.gcfg` and `/etc/rstudio-connect/chronicle/chronicle-local.gcfg`, with the `Environment` of this server and the `Address` of the V2 server. Before Connect 2026.11, set `[Server] Enabled = true`.
3. Restart Connect with `sudo systemctl restart rstudio-connect`.
4. Check the Connect log for `Failed to start Chronicle` or `Chronicle exited with error`. Connect keeps running when Chronicle does not start, so the log is the only sign.

On Kubernetes, use chart `rstudio-connect` 0.21.0 or later, and add these values to the release:

```yaml
chronicle:
  localConfig:
    Agent:
      Environment: dept-a
    Server:
      Enabled: false    # true before Connect 2026.11
      Address: http://chronicle-server.example.com:5252
config:
  Chronicle:
    Enabled: true
    LocalStorageEnabled: true
  OpenTelemetry:
    Enabled: true
```

Keep the chart default `prometheus.enabled: true`. Then remove the V1 sidecar: drop `chronicleAgent.enabled: true` and any `chronicle-agent` container under `pod.sidecar`, and upgrade the release. Revoke the Connect API key of the sidecar as on a VM, and delete the Secret or values entry that held it. This repository runs only Docker Compose, so it has not run these values.

### Step 4: Move Workbench A

```sh
sh legacy-v1/scripts/migrate-step.sh workbench-a
```

The script does the same as for Connect, with the Workbench settings from [config/workbench-a/](../config/workbench-a/) and `Environment = "dept-a"`. It also reads the Workbench log for Chronicle, `/var/log/rstudio/rstudio-server/chronicle.log`, for `failed to run collector`.

Workbench B keeps sending to V1 until the next step, so both servers are in use, and each host sends to exactly one of them:

```sh
sh scripts/check-data.sh --host workbench-a --env dept-a --metric pwb_
sh legacy-v1/scripts/check-v1.sh --host workbench-b
```

On a VM, remove the V1 agent and its configuration file as for Connect. Then revoke the Workbench admin token that V1 needed. List the admin tokens to find its name, which in this setup is `Posit Chronicle Agent`:

```sh
sudo rstudio-server list-api-tokens --type admin
sudo rstudio-server revoke-api-token 'Posit Chronicle Agent'
```

Then add the [Workbench settings](../README.md#workbench) from the main README to `/etc/rstudio/rserver.conf` and `/etc/rstudio/chronicle-local.gcfg`, and restart with `sudo systemctl restart rstudio-server`. Keep the `LogOTLPEndpoint` line in `chronicle-local.gcfg`. Without it, Workbench before 2026.11 gives its Chronicle an address it cannot listen on, and no Workbench data reaches the server ([main README](../README.md#session-events-and-logotlpendpoint)). Chronicle runs on the Workbench server nodes, so every node needs these settings.

On Kubernetes, use chart `rstudio-workbench` 0.22.0 or later, remove the V1 sidecar as for Connect, and add these values:

```yaml
chronicle:
  localConfig:
    Agent:
      Environment: dept-a
    Server:
      Enabled: false
      Address: http://chronicle-server.example.com:5252
    Workbench:
      LogOTLPEndpoint: 127.0.0.1:5959
config:
  server:
    rserver.conf:
      chronicle-enabled: 1
      metrics-enabled: 1
      workbench-api-admin-enabled: 1
      otel-enabled: 1
      otel-logs-enabled: 1
      otel-logs-endpoint: http://127.0.0.1:5959/v1/logs
```

Revoke the Workbench admin token of the sidecar with the commands above, run in the Workbench pod, and delete the Secret or values entry that held it. As with Connect, this repository has not run these values.

### Step 5: Move Workbench B

```sh
sh legacy-v1/scripts/migrate-step.sh workbench-b
sh scripts/check-data.sh --host workbench-b --env dept-b --metric pwb_
```

This step is the same as step 4, with `Environment = "dept-b"`. A few minutes later, `check-v1.sh --host workbench-b` fails, because Workbench B no longer sends to V1.

### Step 6: Turn on Chronicle in Package Manager

```sh
sh legacy-v1/scripts/migrate-step.sh package-manager
```

Package Manager had no V1 agent, so there is nothing to remove. The script copies the [config/package-manager/](../config/package-manager/) settings from the main setup and restarts Package Manager. It sends data only when someone downloads packages. Install one in a Workbench session, such as `install.packages("jsonlite")`, then run this check:

```sh
sh scripts/check-data.sh --host package-manager --env shared --metric ppm_
```

On a VM, add the [Package Manager settings](../README.md#package-manager) from the main README and restart with `sudo systemctl restart rstudio-pm`.

### Step 7: Check V2

First sign in to Workbench A at http://localhost:8787 and start two R sessions. Sign in to Workbench B at http://localhost:8788 and start one. Wait a minute, then run this step:

```sh
sh legacy-v1/scripts/migrate-step.sh check
```

The script runs `scripts/check-server.sh`, `scripts/check-data.sh`, and `scripts/refine.sh`, then `scripts/check-report.sh --sessions`. That last script writes the usage report and checks that the curated user list and session counts have rows for both `dept-a` and `dept-b`. The Environment filter of the Workbench dashboard then lists both departments, as the [usage report](../README.md#interactively-in-workbench) section of the main README shows.

On real servers, objects appear under `private/` in the bucket within minutes, and under `hourly/` a few minutes after each hour ends. About 30 hours after the first full day starts in Coordinated Universal Time (UTC), that day appears under `daily/` and `curated/`, and the usage report has numbers.

### Step 8: Retire V1

```sh
sh legacy-v1/scripts/migrate-step.sh retire-v1
```

The script confirms that no V1 agent process or package remains, then stops and removes the V1 server. Its data stays in the `chronicle-v1-data` volume. Remove that volume with `sh scripts/stop.sh`, which removes the containers and data of both setups.

On real servers, wait until the first hosts have sent to V2 for a few weeks. Confirm that no V1 agent packages, configuration files, or sidecars remain, and that you have revoked the Connect API keys and Workbench tokens that V1 used. Then decide what to do with the V1 storage. Nothing reads it after this step. If the V1 bucket has object lock, the lock periods might block deleting it until they end.

### Other things to know

- Set `Environment` when each host moves. You cannot relabel data that a host sent without it. If a V1 agent sets `[Agent] Environment`, carry the value over to `chronicle-local.gcfg` unchanged.
- The move does not convert V1 data, which stays in the V1 storage. chronicle.reports reads only V2 data, so its counts start on the day V2 first receives data.
- To roll back one host, turn its built-in Chronicle off, reinstall the V1 agent, and restart the product. To roll back the server, remove the V2 server and its bucket. V1 stays untouched until step 8.
- Workbench session events need the Monitoring feature in the Workbench license.
- With many servers, move a few that are already on supported versions first, to check the new server. Then move the rest in waves: servers ready to move, servers that need a product upgrade, and servers that need network work.
- Only production servers need to move. Non-production servers take product upgrades through their usual process, and either leave Chronicle off or use their own `Environment` value.
- To restart one product after editing its files in `legacy-v1/state/<service>/` yourself, run `sh legacy-v1/scripts/migrate-step.sh restart <service>`. It checks the log the same way the steps do.

## What this rehearsal showed

The steps above ran on Connect and Workbench 2026.06.0 and Package Manager 2026.09.0, sending to a 1.11.1 server. They showed these results:

- Agents bundled in 2026.06 (Chronicle 2026.06.1) and the Package Manager agent (1.2.0) work with the 1.11.1 server.
- Connect before 2026.11 stops a Chronicle that runs as an agent only, so it needs `[Server] Enabled = true`. The main README lists the tested releases.
- Workbench before 2026.11 needs `LogOTLPEndpoint = 127.0.0.1:5959` in `chronicle-local.gcfg`, with the full URL `http://127.0.0.1:5959/v1/logs` in `otel-logs-endpoint`. Tests of that pair covered Workbench 2026.06.0 to 2026.11.1. Without the line, the Chronicle collector stops with `too many colons in address`.
- Workbench reads `chronicle-local.gcfg` from `/etc/rstudio/` on both 2026.06.0 and 2026.11.1, by linking it into `/var/lib/rstudio-server`.
- Workbench gives its built-in Chronicle its own API token when `workbench-api-admin-enabled=1`, so nobody makes a token by hand.
- Workbench session events arrive, with a license that has the Monitoring feature.
- `Environment` set on 2026.06 products reaches the curated data, so the two Workbench servers show as `dept-a` and `dept-b`.
- Package Manager 2026.09 keeps its Chronicle running as an agent only, with no extra setting.
- An unknown key in the Connect 2026.06 `chronicle-local.gcfg` shows in the Connect log only as `Chronicle exited with error: exit status 1`, followed by `Failed to start Chronicle`. The Connect log does not include the message from Chronicle itself.
- In the demo, the V1 server used 31 mebibytes (MiB) of memory and the V2 server 56 MiB, each under 2% of one CPU.
- This rehearsal did not check whether Connect 2026.06 gives content hits a content type, because nobody published content. Connect 2026.11.1 does.
