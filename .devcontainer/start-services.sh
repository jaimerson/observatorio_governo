#!/usr/bin/env bash
# Starts PostgreSQL, Redis and Elasticsearch inside the container. Safe to run repeatedly.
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

if curl -fs http://localhost:9200 >/dev/null 2>&1; then
  echo "elasticsearch: already running"
else
  echo "elasticsearch: starting"
  # Daemonized, runs as the current (non-root) user; logs in /opt/elasticsearch/logs.
  /opt/elasticsearch/bin/elasticsearch -d -p /tmp/elasticsearch.pid >/tmp/elasticsearch-start.log 2>&1 || true
fi

# Wait until all three accept connections (Elasticsearch takes the longest).
for _ in $(seq 1 90); do
  if pg_isready -q && redis-cli ping >/dev/null 2>&1 && curl -fs http://localhost:9200 >/dev/null 2>&1; then
    echo "services: ready"
    exit 0
  fi
  sleep 1
done
echo "services: timed out waiting for postgres/redis/elasticsearch (see /tmp/elasticsearch-start.log)" >&2
exit 1
