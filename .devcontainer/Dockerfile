FROM mcr.microsoft.com/devcontainers/ruby:4.0-trixie

# Native services (no docker-compose): PostgreSQL 17 and Redis run as processes
# inside this container. Also: libs for the pg gem / Active Storage, CLI clients,
# git + an SSH client, and headless Chromium for the browser specs (spec/system).
RUN apt-get update \
 && export DEBIAN_FRONTEND=noninteractive \
 && apt-get install -y --no-install-recommends \
      postgresql-17 postgresql-contrib postgresql-client-17 libpq-dev \
      redis-server redis-tools \
      libvips42t64 libyaml-dev \
      chromium fonts-liberation \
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

# Elasticsearch (powers deputy search), also a plain process inside this container.
# The tarball bundles its own JDK. It refuses to run as root, so it is owned by
# the vscode user and started by start-services.sh. Single node, security off,
# listening on localhost only: for development, never expose it.
ARG ELASTICSEARCH_VERSION=8.19.26
RUN cd /tmp \
 && curl -fsSLO "https://artifacts.elastic.co/downloads/elasticsearch/elasticsearch-${ELASTICSEARCH_VERSION}-linux-x86_64.tar.gz" \
 && curl -fsSLO "https://artifacts.elastic.co/downloads/elasticsearch/elasticsearch-${ELASTICSEARCH_VERSION}-linux-x86_64.tar.gz.sha512" \
 && sha512sum -c "elasticsearch-${ELASTICSEARCH_VERSION}-linux-x86_64.tar.gz.sha512" \
 && tar -xzf "elasticsearch-${ELASTICSEARCH_VERSION}-linux-x86_64.tar.gz" -C /opt \
 && mv "/opt/elasticsearch-${ELASTICSEARCH_VERSION}" /opt/elasticsearch \
 && rm -f /tmp/elasticsearch-* \
 && printf '%s\n' \
      'cluster.name: observatorio-dev' \
      'discovery.type: single-node' \
      'network.host: 127.0.0.1' \
      'http.port: 9200' \
      'xpack.security.enabled: false' \
      'xpack.ml.enabled: false' \
      'ingest.geoip.downloader.enabled: false' \
    >> /opt/elasticsearch/config/elasticsearch.yml \
 && printf '%s\n' '-Xms512m' '-Xmx512m' > /opt/elasticsearch/config/jvm.options.d/heap.options \
 && chown -R vscode:vscode /opt/elasticsearch

# rtk (https://github.com/rtk-ai/rtk) shortens the output of shell commands before Claude Code reads it; setup.sh
# installs its hook. This is its Apache-2.0 edition. To update, change the version and the checksum together
# (checksums.txt in the release).
ARG RTK_VERSION=1.4.0
ARG RTK_SHA256=73a40ba6c7a1c4d2dc92f59976dfb043203e52d714d20efc906297a254a7a838
RUN cd /tmp \
 && curl -fsSLo rtk.tar.gz "https://github.com/rtk-ai/rtk/releases/download/v${RTK_VERSION}/rtk-oss-x86_64-unknown-linux-musl.tar.gz" \
 && echo "${RTK_SHA256}  rtk.tar.gz" | sha256sum -c - \
 && tar -xzf rtk.tar.gz --no-same-owner -C /usr/local/bin rtk \
 && rm rtk.tar.gz \
 && rtk --version
