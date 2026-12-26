#!/usr/bin/env bash
# One-time setup after the container is created: start services, install rtk's
# Claude Code hook and the gems, create and migrate the databases.
set -euo pipefail
cd "$(dirname "$0")/.."

bash .devcontainer/start-services.sh

# Claude Code's hook for rtk, in this container's ~/.claude only. Never worth failing the setup for.
rtk init -g --agent claude --auto-patch </dev/null || echo "rtk: could not install its Claude Code hook" >&2

bundle install
bin/rails db:prepare
RAILS_ENV=test bin/rails db:prepare
