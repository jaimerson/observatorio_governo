#!/usr/bin/env bash
# Starts PostgreSQL and Redis inside the container. Safe to run repeatedly.
set -euo pipefail

if pg_isready -q; then
  echo "postgres: already running"
else
  echo "postgres: starting"
  sudo pg_ctlcluster 17 main start
fi

if redis-cli ping >/dev/null 2>&1; then
  echo "redis: already running"
else
  echo "redis: starting"
  sudo runuser -u redis -- redis-server \
    --daemonize yes \
    --bind 127.0.0.1 \
    --port 6379 \
    --dir /var/lib/redis \
    --logfile /var/log/redis/redis-server.log
fi

# Wait until both accept connections.
for _ in $(seq 1 30); do
  if pg_isready -q && redis-cli ping >/dev/null 2>&1; then
    echo "services: ready"
    exit 0
  fi
  sleep 1
done
echo "services: timed out waiting for postgres/redis" >&2
exit 1
