# Database backups

Two daily Kubernetes CronJobs (`k8s/app/30-backups.yml`, times in America/Sao_Paulo), both running the project
image like the migration Job does. The code is in `app/lib/database_backup/`, the tasks in `lib/tasks/backup.rake`.

```
05:00  backup-production   rails backup:production
         pg_dump (custom format) of the production database -> checked with pg_restore --list
         -> s3://$S3_DATABASE_BACKUPS_BUCKET/latest.dump

06:00  backup-development  rails backup:development      (pod = project image + a throwaway postgres:17 sidecar)
         download the production latest.dump -> pg_restore into the sidecar -> psql script/obfuscate.sql
         -> pg_dump of the scrubbed copy -> checked -> s3://$S3_DEV_DATABASE_BACKUPS_BUCKET/latest.dump

developers: bin/download_dump -> tmp/development.dump (only if the dump in S3 is newer than the file there)
            bin/load_dump     -> the same, then replaces your development database with it
```

- **Nothing is replaced by a bad run.** `latest.dump` is overwritten only after the dump finished and read back
  with `pg_restore --list`. A failure is reported to Sentry (`IssueReporter`, fingerprint `database-backup-*`) and
  fails the Job (`kubectl -n observatorio get jobs`, `logs job/<name>`).
- **The scrubbing job never touches the real database.** Its pod has no `role: app` label (the network policy
  keeps it away from Postgres), no `DATABASE_URL`, and the task refuses a scratch database that is not on
  `127.0.0.1`/`localhost` or a development bucket equal to the production one. Postgres in the sidecar listens
  on the pod's loopback only.
- **`script/obfuscate.sql`** is where sensitive data gets scrubbed. It runs with `psql` in a single transaction, so
  one error aborts the whole thing and nothing is published. Today it deletes the TSE candidates (and their
  assets) who are not one of our deputies; when a table gets users or any other personal data, scrub it there in the
  same pull request. Not scrubbed: `deputies.cpf`, `expenses.supplier_tax_id` and the deputies' own `candidacies.cpf`,
  so the development dump still holds those: keep that bucket private.
- The task also sets the dump's recorded Rails environment to `development` (`ar_internal_metadata`), or Rails
  would refuse `db:drop`/`db:reset` on a database loaded from it.
- `latest.dump` is overwritten each day. Turn on **versioning** (with a lifecycle rule that expires old versions)
  on the production bucket if you want history, or a ransomware-style overwrite you can undo.

## Configuration (GitHub environment `production`)

| Kind | Name | Meaning |
|---|---|---|
| Secret | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | The IAM user the CronJobs use for both buckets |
| Variable | `AWS_REGION` | The buckets' region |
| Variable | `S3_DATABASE_BACKUPS_BUCKET` | Bucket for the production dumps (private) |
| Variable | `S3_DEV_DATABASE_BACKUPS_BUCKET` | Bucket for the scrubbed development dumps |

The deploy workflow writes the secrets to a `0600` file that it ships over SSH; `script/deploy.sh` turns it into
the `backup-credentials` Secret (server-side apply, so no copy lands in an annotation) and deletes the file. The
bucket names and the region go into the `site-config` ConfigMap with the other variables. A missing value is a warning in the
deploy log, not a failed deploy; the CronJob then fails (and reports) when it runs.

Minimal IAM policy for that user: `s3:PutObject` on the production bucket and `s3:GetObject` on the same,
`s3:PutObject` on the development bucket. Developers need only `s3:GetObject` on the development bucket (their
own user, not this one).

## Sizing

The CronJobs use `emptyDir` scratch space (`sizeLimit` 4Gi for dumps, 10Gi for the sidecar's data files) and
512Mi/768Mi memory limits. Raise them in `k8s/app/30-backups.yml` when the database outgrows them; a pod over its
limit is evicted or OOM-killed and the Job fails. The node is small, so the schedule keeps them away from deploys.

## Running one by hand

```sh
kubectl -n observatorio create job --from=cronjob/backup-production backup-production-manual
kubectl -n observatorio logs -f job/backup-production-manual
kubectl -n observatorio create job --from=cronjob/backup-development backup-development-manual
```

## Developers: `bin/download_dump` and `bin/load_dump`

```sh
export S3_DEV_DATABASE_BACKUPS_BUCKET=... AWS_REGION=... AWS_ACCESS_KEY_ID=... AWS_SECRET_ACCESS_KEY=...
bin/download_dump   # only downloads, to tmp/development.dump; a second run says it is already the latest
bin/load_dump       # downloads (same rule), then DROPS and recreates your development database from it
```

`bin/load_dump` always replaces the development database (never another environment), after checking that the
dump reads back, so a bad download does not cost you your data. Open connections are cut off.

The file's modification time is set to the object's `Last-Modified`, and the next run sends it as
`If-Modified-Since`: S3 answers "not modified" without sending the dump. Delete `tmp/development.dump` to force a
download. It is a `pg_dump` custom-format archive; to restore it by hand use `pg_restore`, not `psql`.
