#!/usr/bin/env bash
# One-time setup after the container is created: start services, install gems,
# create and migrate the databases.
set -euo pipefail
cd "$(dirname "$0")/.."

bash .devcontainer/start-services.sh

bundle install
bin/rails db:prepare
RAILS_ENV=test bin/rails db:prepare
