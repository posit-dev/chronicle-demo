#!/bin/sh
# Startup wrapper for the product containers:
#   product-entrypoint.sh connect|workbench|package-manager
#
# On every start it rebuilds the product's config from the image's original
# file plus the additions in /config, and installs each file /config provides.
# A restart therefore never duplicates keys, and editing the files in /config
# followed by `docker compose restart <service>` changes the running product.
# Then it runs the image's normal startup.
set -eu

product=${1:?usage: product-entrypoint.sh connect|workbench|package-manager}

# Package Manager's image runs as rstudio-pm, not root.
if [ "$(id -u)" -eq 0 ]; then
  state_dir=/var/lib/chronicle-example
else
  state_dir=$HOME/.chronicle-example
fi
mkdir -p "$state_dir"

# rebuild <live config> <additions>: writes the image's original config, saved
# on the first start, followed by the additions.
rebuild() {
  orig=$state_dir/$(basename "$1").orig
  [ -f "$orig" ] || cp -p "$1" "$orig"
  {
    cat "$orig"
    if [ -f "$2" ]; then
      printf '\n'
      cat "$2"
    fi
  } >"$1"
}

# place <source> <destination> [owner]: installs the source file, or, when
# /config doesn't provide it, puts back what the image had at the destination.
place() {
  saved=$state_dir/$(printf '%s' "$2" | tr / _)
  if [ ! -e "$saved.orig" ] && [ ! -e "$saved.absent" ]; then
    if [ -f "$2" ]; then
      cp -p "$2" "$saved.orig"
    else
      : >"$saved.absent"
    fi
  fi
  if [ -f "$1" ]; then
    cp "$1" "$2"
    chmod 0644 "$2"
    if [ -n "${3:-}" ]; then
      chown "$3" "$2"
    fi
  elif [ -f "$saved.orig" ]; then
    cp -p "$saved.orig" "$2"
  else
    rm -f "$2"
  fi
}

# The legacy V1 agent, for the legacy setup only. With INSTALL_V1_AGENT=1 it's
# installed on the container's first start. The images have no systemd, so it
# runs in the background of the container, restarted every 5 seconds as its
# systemd unit does: it exits at startup while the product isn't answering yet.
# It runs only while its package is installed and /config has its
# configuration, so removing the package during the migration stops it for good.
v1_agent() {
  if [ "${INSTALL_V1_AGENT:-}" = 1 ] && [ ! -e "$state_dir/v1-agent-installed" ]; then
    deb=posit-chronicle-agent_${V1_CHRONICLE_VERSION}_$(dpkg --print-architecture).deb
    curl -fsSL -o "/tmp/$deb" \
      "https://dl.posit.co/public/pro/deb/any-distro/pool/any-version/main/p/po/posit-chronicle-agent_${V1_CHRONICLE_VERSION}/$deb"
    apt-get install -y "/tmp/$deb"
    rm -f "/tmp/$deb"
    : >"$state_dir/v1-agent-installed"
  fi
  if [ -f /config/v1-agent.gcfg ] && [ -x /usr/local/bin/chronicle-agent ]; then
    # A fresh runtime directory on every start, as systemd gives the agent. A
    # socket left from before a restart stops the agent from starting.
    rm -rf /run/posit-chronicle-agent
    mkdir -p /etc/posit-chronicle-agent /var/lib/posit-chronicle-agent /run/posit-chronicle-agent
    cp /config/v1-agent.gcfg /etc/posit-chronicle-agent/posit-chronicle-agent.gcfg
    (
      while [ -x /usr/local/bin/chronicle-agent ]; do
        /usr/local/bin/chronicle-agent >>/var/log/chronicle-agent.log 2>&1 || true
        sleep 5
      done
    ) &
  fi
}

case $product in
  connect)
    rebuild /etc/rstudio-connect/rstudio-connect.gcfg /config/additions.gcfg
    # Chronicle creates its socket here, so the directory belongs to its user.
    install -d -o posit-chronicle -g posit-chronicle /etc/rstudio-connect/chronicle
    place /config/chronicle-local.gcfg /etc/rstudio-connect/chronicle/chronicle-local.gcfg posit-chronicle:posit-chronicle
    v1_agent
    exec /usr/local/bin/startup.sh
    ;;
  workbench)
    rebuild /etc/rstudio/rserver.conf /config/additions.conf
    place /config/chronicle-local.gcfg /etc/rstudio/chronicle-local.gcfg
    place /config/repos.conf /etc/rstudio/repos.conf
    v1_agent
    exec /usr/bin/supervisord -c /etc/supervisor/supervisord.conf
    ;;
  package-manager)
    rebuild /etc/rstudio-pm/rstudio-pm.gcfg /config/additions.gcfg
    place /config/chronicle-local.gcfg /etc/rstudio-pm/chronicle/chronicle-local.gcfg
    # A restarted container still has the previous run's PID file and Chronicle
    # socket, which stop Package Manager and its Chronicle from starting.
    rm -f /var/run/rstudio-pm/rstudio-pm.pid /etc/rstudio-pm/chronicle/server.sock
    exec /usr/local/bin/startup.sh
    ;;
  *)
    echo "unknown product: $product" >&2
    exit 2
    ;;
esac
