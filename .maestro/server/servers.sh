#!/bin/bash
# Throwaway RomM servers for the save flows, see ../README.md.
#
#   servers.sh up [server ...]     start a and b, create users, scan the games
#   servers.sh down                remove containers, volumes and passwords
#   servers.sh reset [server ...]  forget every save, state and device, in seconds
#   servers.sh stop|start a        server gone (connection refused) and back
#   servers.sh pause|unpause a     server hangs (no answer) and back
#
# Servers: a and b, and with an older RomM 461 (4.6.1) and 481 (4.8.1).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
export E2E_HOME=${E2E_HOME:-$HOME/.cache/romm-e2e}
context=${E2E_DOCKER_CONTEXT:-desktop-linux}

compose() { # <server> <compose arguments>
  local name=$1; shift
  case $name in
    a) export E2E_VERSION=5.5.2 E2E_PORT=18180 E2E_ALT_PORT=18182 ;;
    b) export E2E_VERSION=5.5.2 E2E_PORT=18181 E2E_ALT_PORT=18183 ;;
    461) export E2E_VERSION=4.6.1 E2E_PORT=18186 E2E_ALT_PORT=18187 ;;
    481) export E2E_VERSION=4.8.1 E2E_PORT=18188 E2E_ALT_PORT=18189 ;;
    *) echo "unknown server: $name" >&2; exit 2 ;;
  esac
  export E2E_LIBRARY=$E2E_HOME/library-$name
  docker --context "$context" compose -p "romm-e2e-$name" --env-file "$E2E_HOME/env" -f "$here/compose.yaml" "$@"
}

db() { # <server> <client> <arguments>
  local name=$1 client=$2; shift 2
  # shellcheck disable=SC2016
  compose "$name" exec -T db sh -c '"$0" -uromm -p"$MARIADB_PASSWORD" "$@" romm' "$client" "$@"
}

reset() { # <server ...>
  local name
  for name in "$@"; do
    compose "$name" start romm 2>/dev/null
    db "$name" mariadb < "$E2E_HOME/$name.sql"
    compose "$name" exec -T romm sh -c 'rm -rf /romm/assets/*'
    python3 "$here/romm.py" "$name" wait
  done
}

secret() { openssl rand -hex 16; }

up() { # <server ...>
  mkdir -p "$E2E_HOME"; chmod 700 "$E2E_HOME"
  if [ ! -f "$E2E_HOME/env" ]; then
    (umask 077; {
      echo "E2E_DB_PASSWORD=$(secret)"
      echo "E2E_AUTH_KEY=$(secret)$(secret)"
      echo "E2E_PASSWORD=$(secret)"
    } > "$E2E_HOME/env")
  fi
  local name
  for name in "$@"; do
    mkdir -p "$E2E_HOME/library-$name/roms/gb"
    compose "$name" up -d --quiet-pull
  done
  for name in "$@"; do
    python3 "$here/romm.py" "$name" setup
    [ -f "$E2E_HOME/$name.sql" ] || db "$name" mariadb-dump > "$E2E_HOME/$name.sql"
  done
}

down() {
  local name
  for name in a b 461 481; do
    [ -d "$E2E_HOME/library-$name" ] || continue
    compose "$name" down -v --remove-orphans
    rm -rf "${E2E_HOME:?}/library-$name"
    rm -f "${E2E_HOME:?}/$name.sql"
  done
  rm -f "${E2E_HOME:?}/env"
  rmdir "$E2E_HOME" 2>/dev/null || true
}

command=${1:-}
[ $# -eq 0 ] || shift
case $command in
  up|reset)
    [ $# -gt 0 ] || set -- a b
    "$command" "$@" ;;
  down) down ;;
  stop) compose "$1" stop -t 2 romm ;;
  start) compose "$1" start romm; python3 "$here/romm.py" "$1" wait ;;
  pause|unpause) compose "$1" "$command" romm ;;
  scan)
    # Before 4.9.0 a scan can only be started from the web page or in here.
    compose "$1" exec -T -w /backend romm python3 -c \
      'import asyncio; from endpoints.sockets.scan import scan_platforms; asyncio.run(scan_platforms([], []))' ;;
  *) sed -n '2,10p' "$0"; exit 2 ;;
esac
