# News from the outlets' feeds

We read the RSS/Atom feeds listed in `config/news_sources.yml` and keep, for each article, the headline, the link,
the date and the feed's own summary (plain text, cut at 1,000 characters: several outlets put the whole article
there). Readers only ever get headline, outlet, date and a link to the original; no full text, no images.

## How it runs

```
ScheduleNewsFetchJob (cron, every 5 minutes)
  -> FetchNewsFeedJob, one per source whose `every` minutes have passed (one HTTP call)
       News::Client  -> NewsFeedParser -> NewsArticleImporter -> news_articles
```

- `News::Client` is the only way to fetch a feed, from jobs and `rake fetch:news` (`SOURCE=key` for one), never in a
  web request. It sends `If-None-Match` / `If-Modified-Since` (kept in `news_feeds`), caps the response at 3 MB
  after decompression and 30 seconds, follows redirects only within the same host and throttles per host.
- Each host has its own circuit breaker (the class `Camara::CircuitBreaker`, separate Redis keys), so one failing
  outlet never holds the others back. Sentry hears about it after 5 consecutive failures; a feed we can't read
  (4xx, not XML) is reported with the fingerprint `news-feed-failed` + source.
- The parser refuses documents with a DTD (entity expansion, external references) and never goes to the network.
- Articles are upserted by canonical URL (no fragment, `utm_*` or other tracking parameters). Items older than 30
  days are not taken.

## Adding or disabling a source

Add an entry to `config/news_sources.yml` (the file explains the fields) and deploy. Before adding one, check that
`robots.txt` allows the feed's path and that the outlet's terms don't forbid linking to its headlines. Use the
final URL: a redirect to another host is refused. `enabled: false` stops fetching; stored articles stay. The
privacy policy lists the enabled outlets by itself.

## What was checked (December 2026)

| Outlet | Note |
|---|---|
| Poder360 | General feed: the Congress section has none. 10 items, so fetched often |
| Agência Câmara | Politics feed, 10 items |
| Agência Senado | The URL needs `/RSS` |
| Estadão, Gazeta do Povo | `robots.txt` blocks named AI crawlers (not us); the feed paths are allowed |
| O Globo, Valor, G1 | The description carries the article's whole text; we cut it |
