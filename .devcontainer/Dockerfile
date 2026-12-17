FROM mcr.microsoft.com/devcontainers/ruby:4.0-trixie

# Native services (no docker-compose): PostgreSQL 17 and Redis run as processes
# inside this container. Also: libs for the pg gem / Active Storage, CLI clients,
# and git + an SSH client.
RUN apt-get update \
 && export DEBIAN_FRONTEND=noninteractive \
 && apt-get install -y --no-install-recommends \
      postgresql-17 postgresql-contrib postgresql-client-17 libpq-dev \
      redis-server redis-tools \
      libvips42t64 libyaml-dev \
      git openssh-client \
 && apt-get clean && rm -rf /var/lib/apt/lists/*

# Let the dev user connect to Postgres over the local socket without a password
# (peer auth), with rights to create the app's databases.
RUN pg_ctlcluster 17 main start \
 && su postgres -c "createuser --superuser vscode" \
 && pg_ctlcluster 17 main stop

# Redis runs as the redis user; make sure its data/log dirs exist.
RUN mkdir -p /var/lib/redis /var/log/redis \
 && chown redis:redis /var/lib/redis /var/log/redis
