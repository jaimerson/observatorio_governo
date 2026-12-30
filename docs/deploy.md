# Deployment (k3s on a single VPS)

Merging to `main` runs CI, then `.github/workflows/deploy.yml`: build the image, push it
to GHCR, copy `k8s/` + `script/deploy.sh` to the server over SSH and run the script.
It can also be [run by hand](#changed-a-secret-or-a-variable-run-the-workflow).

```
k8s/platform/       applied BY HAND, once: namespace, RBAC, Postgres, Redis, network policy, ingress/TLS
k8s/app/            applied by every deploy: config, web (2 replicas), sidekiq (1), backup CronJobs
k8s/templates/      migration and post-deploy Jobs, created per deploy
k8s/elasticsearch/  applied last by every deploy
script/deploy.sh    the deploy itself (runs on the server)
```

## When a deploy is skipped

A merge that only touches documentation (`*.md` in the root, `LICENSE`, `docs/`, `.github/ISSUE_TEMPLATE/`) does not
deploy: the workflow's `check` job (`script/deploy_needed.sh`) logs the reason and the `deploy` job shows as skipped.
It compares with the last commit that was **successfully deployed**, not with the parent, so code whose deploy failed
still goes out with the next merge. That commit is read from the URL of the `production` deployment on GitHub. If it
cannot be determined, the deploy runs.

## Changed a secret or a variable? Run the workflow

Actions tab → **Deploy** → **Run workflow**, branch `main` (other branches are refused). It runs the whole deploy
with the current GitHub secrets and variables: `site-config`, `backup-credentials` and `oauth-credentials` are
rewritten and the pods are replaced, so they read the new values (and those of Secrets you edited by hand, such as
`app`). A secret you *removed* leaves its Kubernetes Secret as it was (delete it with `kubectl` to turn it off).

- **rebuild** unchecked (default): redeploys the image already built for the tip of `main`, without building. If the
  tip only added documentation, that is the last deployed image. If there is no image to reuse, the run fails and
  tells you to check the box.
- **rebuild** checked: builds and pushes the image of the tip of `main` again. CI must have passed for it.

The `production` deployment records the commit that was really deployed. In Settings → Environments → `production`,
keep **Deployment branches** restricted to `main`: a run from another branch uses that branch's copy of the workflow,
so only this setting truly protects the production secrets. If a new value stops the app from booting, the rollback
restores the previous pods' template but not the previous value: fix it and run the workflow again.

## How a deploy works

1. **Elasticsearch is scaled to 0** to free ~1 GB: the rolling update (`maxSurge: 1`,
   `maxUnavailable: 0`) briefly runs 3 web pods. Search falls back to Postgres
   (`DeputySearch`); index updates that fail meanwhile are retried by Sidekiq.
2. A **migration Job** runs `db:migrate:with_data` once (creates and loads a new database first). If it fails, nothing is rolled out.
3. `web` and `sidekiq` are updated. If the new pods are not ready in 5 minutes both are
   rolled back with `kubectl rollout undo`.
4. **Elasticsearch is started again, always**, even after a failure.
5. After a good rollout, with Elasticsearch up, a **post-deploy Job** runs `rails deploy:after`:
   it runs the pending **data migrations** (`data:migrate`, files in `db/data`), then **rebuilds the
   search index** (`search:rebuild`: a new index is built and swapped in, so search keeps working).
   A failure here is reported to Sentry and shown in the deploy log but does not fail or roll back
   the deploy; the next deploy retries.

The migration Job (step 2) runs `db:migrate:with_data`: schema migrations plus any `inline!` data
migrations, ordered by timestamp. What goes in schema versus data migrations, and why schema
migrations must not queue jobs or reindex: [docs/migrations.md](migrations.md).

Rollbacks revert code, not the schema: keep migrations backward compatible with the
previous release (add columns first, remove them in a later deploy).
Manual rollback: `kubectl -n observatorio rollout undo deployment/web deployment/sidekiq`.

## One-time server setup

Run as root on the VPS (prefix with `sudo` if you log in as another admin user). Use a plain
Ubuntu LTS image, not one with Docker or a control panel preinstalled.

```sh
# Basics
apt update && apt -y upgrade && apt -y install ufw git gettext-base   # gettext-base: envsubst

# Firewall. Confirm key-based SSH works before enabling it.
ufw allow 22/tcp && ufw allow 80/tcp && ufw allow 443/tcp
# k3s's pod and service networks (its defaults). Without these ufw drops pod -> DNS and
# pod -> Kubernetes API traffic, and the cluster fails in confusing ways.
ufw allow from 10.42.0.0/16 to any
ufw allow from 10.43.0.0/16 to any
ufw enable

# Swap (safety net on 4 GB) and the sysctl Elasticsearch wants
fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab
echo 'vm.max_map_count=262144' > /etc/sysctl.d/99-elasticsearch.conf && sysctl --system

# k3s (single node; bundles Traefik, which listens on 80/443)
curl -sfL https://get.k3s.io | sh -

# cert-manager (check the latest release first)
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.16.2/cert-manager.yaml
kubectl -n cert-manager rollout status deploy/cert-manager-webhook   # wait before applying the ClusterIssuer
```

If your provider has a firewall in its control panel, allow only 22/80/443 there as well.
Prefer SSH keys only: set `PasswordAuthentication no` in `/etc/ssh/sshd_config` (and check `/etc/ssh/sshd_config.d/*.conf`, which can override it), then
`systemctl reload ssh`. If you log in as root, `PermitRootLogin prohibit-password` keeps root
key-only.

### DNS

Point `A` records for `observatoriodogoverno.com.br` and `www.observatoriodogoverno.com.br`
at the server's IPv4 (and `AAAA` if you use IPv6) **before** applying the ingress, so
Let's Encrypt can validate.

### Secrets (never committed)

```sh
kubectl apply -f k8s/platform/00-namespace.yml
kubectl -n observatorio create secret generic postgres --from-literal=password="$(openssl rand -hex 24)"
kubectl -n observatorio create secret generic app \
  --from-literal=RAILS_MASTER_KEY='<contents of config/master.key>' \
  --from-literal=DATABASE_URL="postgres://observatorio_governo:$(kubectl -n observatorio get secret postgres -o jsonpath='{.data.password}' | base64 -d)@postgres:5432/observatorio_governo_production" \
  --from-literal=SENTRY_DSN='<dsn>'   # optional; omit to leave error monitoring off
```

If the GHCR package stays private, also create a pull secret (PAT with `read:packages`):
`kubectl -n observatorio create secret docker-registry ghcr --docker-server=ghcr.io --docker-username=<user> --docker-password=<PAT>`.
Otherwise make the package public after the first push (GitHub → Packages → settings).

### Platform resources

```sh
kubectl apply -f k8s/platform/
# The Let's Encrypt contact email is personal data and this repo is public, so it is
# not committed: pass it when applying the issuer (it is not a secret, just not in git).
LETSENCRYPT_EMAIL=you@example.com envsubst < k8s/templates/cluster-issuer.yml | kubectl apply -f -
```

### The CI deploy user

CI logs in over SSH as a normal user whose kubeconfig can only act inside the
`observatorio` namespace (RBAC in `k8s/platform/10-rbac.yml`; no access to Secrets except the ones it writes, `backup-credentials` and `oauth-credentials`).
On a server set up before a name was added there, apply it again as root: `kubectl apply -f k8s/platform/10-rbac.yml`.

```sh
adduser --disabled-password deploy
install -d -m 700 -o deploy -g deploy /home/deploy/.ssh
# paste the PUBLIC half of a fresh key pair (ssh-keygen -t ed25519 -f deploy_key):
echo 'ssh-ed25519 AAAA... ci' > /home/deploy/.ssh/authorized_keys
chown deploy:deploy /home/deploy/.ssh/authorized_keys && chmod 600 /home/deploy/.ssh/authorized_keys

# kubeconfig for the `deployer` ServiceAccount
TOKEN=$(kubectl -n observatorio get secret deployer-token -o jsonpath='{.data.token}' | base64 -d)
CA=$(kubectl -n observatorio get secret deployer-token -o jsonpath='{.data.ca\.crt}')
install -d -m 700 -o deploy -g deploy /home/deploy/.kube
cat > /home/deploy/.kube/config <<KUBE
apiVersion: v1
kind: Config
clusters: [{name: k3s, cluster: {server: "https://127.0.0.1:6443", certificate-authority-data: "$CA"}}]
users: [{name: deployer, user: {token: "$TOKEN"}}]
contexts: [{name: k3s, context: {cluster: k3s, user: deployer, namespace: observatorio}}]
current-context: k3s
KUBE
chown deploy:deploy /home/deploy/.kube/config && chmod 600 /home/deploy/.kube/config
```

Install `kubectl` for that user if it is not on the PATH (`ln -s /usr/local/bin/k3s /usr/local/bin/kubectl`
is created by the k3s installer already).

### GitHub

Settings → Environments → `production` (optionally add required reviewers). Put these on
the **environment**.

**Variables** (not sensitive: visible to anyone who can edit the repo settings, shown in logs):

| Variable | Required | Value |
|---|---|---|
| `DEPLOY_HOST` | yes | server IP or hostname |
| `DEPLOY_USER` | yes | `deploy` |
| `DEPLOY_KNOWN_HOSTS` | yes | output of `ssh-keyscan -t ed25519 <host>` (verify the fingerprint on the server). Public keys: integrity matters, not secrecy |
| `APP_HOST` | yes | `observatoriodogoverno.com.br,www.observatoriodogoverno.com.br`. Enables Host header protection (`/up` is exempt) |
| `LGPD_CONTROLLER_NAME` | yes | who runs the site, named in the privacy/cookie policies |
| `LGPD_CONTACT_EMAIL` | yes | where people send data requests, also published on those pages |
| `LGPD_DPO_NAME` | no | the data protection officer, if any |
| `GA_MEASUREMENT_ID` | no | Google Analytics 4 measurement id; unset means no analytics ([docs/analytics.md](analytics.md)) |
| `SENTRY_TRACES_SAMPLE_RATE` | no | default `0.1` in production |
| `S3_DATABASE_BACKUPS_BUCKET` | for backups | bucket for the daily production dump ([docs/backups.md](backups.md)) |
| `S3_DEV_DATABASE_BACKUPS_BUCKET` | for backups | bucket for the scrubbed development dump |
| `AWS_REGION` | for backups | the buckets' AWS region |
| `CSP_REPORT_ONLY` | no | `1` makes the Content-Security-Policy report instead of block (handy right after a CSP change) |

The `LGPD_*` values are published on the site anyway, but they live in variables rather than
in git because the repo is public. The app **refuses to boot** without the two required
`LGPD_*` ones, and the deploy fails early if a required variable is empty.

**Secrets** (confidential):

| Secret | Value |
|---|---|
| `DEPLOY_SSH_KEY` | the **private** key (`deploy_key`) for the `deploy` user |
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | for the database backup CronJobs; become the `backup-credentials` Secret on each deploy |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | optional, for Google sign-in ([accounts.md](accounts.md)); become the `oauth-credentials` Secret on each deploy |

`SENTRY_RELEASE` is set by the workflow to the commit SHA. The workflow turns the variables
into `release.env`, and `script/deploy.sh` loads that as the `site-config` ConfigMap.

**Not in GitHub at all** (created by hand on the cluster, so CI never sees them; the secrets above are the exception): the
`app` Secret (`RAILS_MASTER_KEY`, `DATABASE_URL`, `SENTRY_DSN`), the `postgres` Secret,
and the Let's Encrypt email (applied once with the issuer). Changing any of those is a
`kubectl` command plus `kubectl -n observatorio rollout restart deploy/web deploy/sidekiq` (or a manual run of the workflow,
which also replaces the pods).

First run: merge to `main`, or run the steps of `script/deploy.sh` by hand after the first
image is pushed (put a `release.env` next to it with the variables above).
Then load data: `kubectl -n observatorio exec deploy/sidekiq -- bundle exec rails fetch:all`
(or wait for the 03:00 chain).

## Checks

```sh
kubectl -n observatorio get pods,ingress,certificate
kubectl -n observatorio logs deploy/web --tail=50
free -h     # memory headroom, especially mid-deploy
```

## Disk: former deputies

The first deploy that collects former deputies (every legislature since 1826) grows the database by gigabytes over
about a week: **check the free disk on the database volume and the backups' size before merging it**, and leave at
least 3 GB free. Measured with synthetic rows, indexes included: about 260 bytes per expense line (~3.5 million
lines expected, ~0.9 GB), 175 per vote, 180 per deputy-month, 140 per authorship. How many votes and bills it adds
was not measured. Watch it with `SELECT pg_size_pretty(pg_database_size(current_database()));`.

Pace, at the defaults (estimates): `ScheduleCatchUpJob` creates about 7,400 deputies in a little over a day (50 per
10 minutes; `UNKNOWN_DEPUTIES_BATCH`). Once no active deputy (in office or on temporary leave) has history left, `ScheduleStatsBackfillJob` collects
former deputies' bills and spending in about 6 days (30 per 10 minutes; `STATS_BACKFILL_FORMER`, 0 pauses it).
