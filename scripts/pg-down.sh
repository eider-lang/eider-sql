#!/bin/sh
# Stops and removes the server that scripts/pg-up.sh started. Always exits 0.
NAME=${EIDER_PG_NAME:-eider-sql-pg-test}
D=$(cd "$(dirname "$0")/.." && pwd -P)/target/pg/$NAME
if command -v initdb >/dev/null 2>&1; then # an installed PostgreSQL (pg-up.sh)
  [ ! -f "$D/postmaster.pid" ] || pg_ctl -D "$D" -m immediate -w stop >/dev/null 2>&1
  [ ! -f "$D/PG_VERSION" ] || rm -rf "$D"
  exit 0
fi
if command -v podman >/dev/null 2>&1; then
  podman rm -f "$NAME" >/dev/null 2>&1
elif command -v flatpak-spawn >/dev/null 2>&1; then
  flatpak-spawn --host podman rm -f "$NAME" >/dev/null 2>&1
fi
exit 0
