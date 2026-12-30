#!/usr/bin/env bash
# Runs ON THE SERVER (the GitHub workflow copies the repo's k8s/ and this script over
# and calls it). Usage: script/deploy.sh ghcr.io/owner/repo:<sha>
#
#   1. stop Elasticsearch   (frees ~1 GB so the rolling update can surge an extra pod)
#   2. run migrations       (one Job; abort the deploy if it fails)
#   3. roll out web+sidekiq (undo both if the new pods never become ready)
#   4. start Elasticsearch  (always, even after a failure or rollback)
#   5. post-deploy Job      (after a good rollout, with Elasticsearch up: data migrations, then the search index;
#                            a failure there warns but does not fail the deploy)
set -euo pipefail

IMAGE="${1:?usage: deploy.sh IMAGE}"
cd "$(dirname "$0")/.."

NS=observatorio
# k3s's kubectl wrapper ignores ~/.kube/config and falls back to the root-only
# /etc/rancher/k3s/k3s.yaml unless KUBECONFIG is set.
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"
k() { kubectl -n "$NS" "$@"; }
RELEASE="$(echo "${IMAGE##*:}" | tr -cd 'a-z0-9' | cut -c1-12)-$(date +%s)"
export IMAGE RELEASE

start_elasticsearch() { # also the EXIT trap: the && / || chain keeps `set -e` from aborting it
  echo "==> Starting Elasticsearch"
  k apply -f k8s/elasticsearch/ \
    && k rollout status statefulset/elasticsearch --timeout=300s \
    || { echo "WARNING: Elasticsearch did not become ready; search stays on the Postgres fallback"; return 1; }
}
trap start_elasticsearch EXIT

# Per-site settings (APP_HOST, LGPD_*, SENTRY_RELEASE...) written by the workflow from
# GitHub variables. --from-env-file reads KEY=VALUE lines literally (no shell, no YAML
# interpolation), so odd characters in a name or email are safe.
[ -f release.env ] || { echo "release.env missing"; exit 1; }
k create configmap site-config --from-env-file=release.env --dry-run=client -o yaml | k apply -f -

# AWS credentials for the backup CronJobs (GitHub environment secrets, shipped in a 0600 file that is deleted as
# soon as it is used). Server-side apply keeps the values out of a last-applied annotation. An empty file means
# the secrets are not configured: the CronJobs then cannot start, which `kubectl get pods` shows.
if [ -s backup-credentials.env ]; then
  k create secret generic backup-credentials --from-env-file=backup-credentials.env --dry-run=client -o yaml \
    | k apply --server-side --force-conflicts -f - \
    || echo "WARNING: could not store the backup credentials; backups keep using the previous ones"
else
  echo "WARNING: no backup credentials were given; the backup CronJobs will not run (docs/backups.md)"
fi
rm -f backup-credentials.env

# Google sign-in credentials, handled like the backup ones. An empty file is a supported state (no sign-in unless
# configured), and leaves any earlier Secret as it was. The deploy user may change this Secret only if
# k8s/platform/10-rbac.yml, which is applied by hand, names it.
if [ -s oauth-credentials.env ]; then
  k create secret generic oauth-credentials --from-env-file=oauth-credentials.env --dry-run=client -o yaml \
    | k apply --server-side --force-conflicts -f - \
    || echo "WARNING: could not store the Google credentials (is k8s/platform/10-rbac.yml applied?); sign-in is unchanged"
else
  echo "WARNING: no Google credentials were given; Google sign-in stays as it was (docs/accounts.md)"
fi
rm -f oauth-credentials.env

echo "==> Stopping Elasticsearch for the duration of the deploy"
k scale statefulset/elasticsearch --replicas=0 || echo "(no Elasticsearch yet)"
k wait --for=delete pod -l app=elasticsearch --timeout=120s || true

# The migration Job reads app-config too, so it must exist before the Job starts (on the
# first deploy nothing has applied it yet).
k apply -f k8s/app/00-config.yml

# Drop earlier migration Jobs (and their pods). The last run stays around until the next
# deploy, so its logs remain available for debugging.
k delete job -l app=migrate --ignore-not-found

echo "==> Migrating ($RELEASE)"
envsubst '${IMAGE} ${RELEASE}' < k8s/templates/migrate-job.yml | k create -f -
deadline=$((SECONDS + 300))
while :; do
  succeeded="$(k get job "migrate-$RELEASE" -o jsonpath='{.status.succeeded}')"
  failed="$(k get job "migrate-$RELEASE" -o jsonpath='{.status.failed}')"
  [ "${succeeded:-0}" -ge 1 ] && break
  if [ "${failed:-0}" -ge 1 ] || [ "$SECONDS" -ge "$deadline" ]; then
    echo "Migration failed or timed out; nothing was rolled out. Logs:"
    k logs "job/migrate-$RELEASE" --tail=100 || true
    exit 1
  fi
  sleep 3
done

echo "==> Rolling out $IMAGE"
# RELEASE is in the pod templates so every deploy replaces the pods, even with the same image: they only read the
# ConfigMaps and Secrets when they start.
for f in k8s/app/*.yml; do
  envsubst '${IMAGE} ${RELEASE}' < "$f" | k apply -f -
done

if ! { k rollout status deployment/web --timeout=300s && k rollout status deployment/sidekiq --timeout=300s; }; then
  echo "Rollout failed; rolling back"
  k rollout undo deployment/web || true
  k rollout undo deployment/sidekiq || true
  k rollout status deployment/web --timeout=300s || true
  exit 1
fi
echo "==> Deployed $IMAGE"

# Search index and data migrations, with the new code live everywhere and Elasticsearch back up.
# (The EXIT trap starts Elasticsearch again, which is then a no-op.) Never fails the deploy.
if start_elasticsearch; then
  echo "==> Post-deploy tasks ($RELEASE)"
  k delete job -l app=post-deploy --ignore-not-found || true
  if envsubst '${IMAGE} ${RELEASE}' < k8s/templates/post-deploy-job.yml | k create -f -; then
    deadline=$((SECONDS + 600))
    while :; do
      succeeded="$(k get job "post-deploy-$RELEASE" -o jsonpath='{.status.succeeded}' || true)"
      failed="$(k get job "post-deploy-$RELEASE" -o jsonpath='{.status.failed}' || true)"
      [ "${succeeded:-0}" -ge 1 ] && break
      if [ "${failed:-0}" -ge 1 ] || [ "$SECONDS" -ge "$deadline" ]; then
        echo "WARNING: post-deploy tasks failed or timed out (the deploy itself is fine). Logs:"
        k logs "job/post-deploy-$RELEASE" --tail=100 || true
        break
      fi
      sleep 3
    done
  else
    echo "WARNING: could not start the post-deploy Job (the deploy itself is fine)"
  fi
else
  echo "WARNING: skipping post-deploy tasks because Elasticsearch is down; they run on the next deploy"
fi
