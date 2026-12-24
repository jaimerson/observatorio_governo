# Performance of the deputy page

`GET /deputados/:id` is the page most visitors land on, so it is the one we measure. This is how, and where it stands.

## How to measure

`script/load_test.rb` is a closed-loop load test: N threads request pages as fast as the server answers, for a few
seconds, and it prints requests per second, latency percentiles and the server's CPU use. Run it only against a
production-mode server on your own machine (it refuses any other host):

```sh
bin/rails assets:precompile                      # once; production mode serves the built assets
export RAILS_ENV=production SECRET_KEY_BASE=$(openssl rand -hex 64) REDIS_URL=redis://localhost:6379/0 \
       DATABASE_URL="postgres:///observatorio_governo_development?username=$USER" PORT=3100 \
       LGPD_CONTROLLER_NAME=bench LGPD_CONTACT_EMAIL=bench@example.invalid
taskset -c 2 bin/rails server -b 127.0.0.1 &     # one process, 3 threads, one core: what a pod is
psql -d observatorio_governo_development -tAc "select '/deputados/'||id from deputies order by random() limit 120" > paths.txt
taskset -c 4-7 script/load_test.rb --paths @paths.txt --levels 1,2,3,4,6,12 --seconds 15 --pid $(pgrep -f "puma.*3100")
```

Notes: the test sends a different `X-Forwarded-For` per request, or the per-IP rate limit (120 pages a minute) would
answer with 429s; the server is pinned to one core so that runs are comparable; and the numbers are for the dev
database, a copy of production. Absolute figures depend on the machine, so compare runs on the same one.

## What "safe" means here

The throughput at which the server is saturated is not a figure to plan with: past it, requests only queue. We take
**the highest rate at which p95 latency stays under 100 ms, with no errors, and keep 20% of headroom below it.**

## Results (one Puma process, 3 threads, one core; 120 random deputies)

| | Before | After |
|---|---|---|
| SQL queries per page | 26 to 27 | **1** |
| Saturation throughput | about 60 req/s | **about 127 req/s** |
| Latency at 3 concurrent: p50 / p95 | 50 / 76 ms | **23 / 33 ms** |
| Latency at 12 concurrent: p50 / p95 | 192 / 253 ms | **94 / 105 ms** |
| Safe rate (p95 under 100 ms, 20% headroom) | about 45 req/s | **about 100 req/s** |

The heaviest page (Arthur Lira, the most votes and declarations) went from 59 to 141 req/s, and p95 at 3 concurrent
from 95 to 31 ms. Nothing failed and the response bytes are identical: the HTML of 58 deputies plus that one, in both
languages, is the same before and after.

Measured when `DeputyPageQuery` was introduced; measure again before relying on
them after the page changes.

## Where the time went

Before, a request spent a third to a half of its time in SQL (26 queries: nine of them counts over bills, five on
legislatures) and the rest in Ruby, a good part of it building ActiveRecord objects and view models for numbers the
page only reads. `DeputyPageQuery` (`app/queries/deputy_page_query.rb`) now asks for the deputy, its party and state,
the first page of votes, the totals of declared assets and the statistics in one statement and builds plain objects
from the answer.

What is left per request is about 6 ms of CPU, mostly rendering the ERB. The next gains, if they are ever needed,
are HTTP caching of the page (`ETag`/`Last-Modified` from the newest of the tables it reads) or more Puma threads
(at saturation the process uses only about 76% of its core with 3 threads, so it waits a little; not tried).
