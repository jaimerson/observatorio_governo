# News from the outlets' feeds

We read the RSS/Atom feeds listed in `config/news_sources.yml` and keep, for each article, the headline, the link,
the date and the feed's own summary (plain text, cut at 1,000 characters: several outlets put the whole article
there). Readers only ever get headline, outlet, date and a link to the original; no full text, no images.

## How it runs

```
ScheduleNewsFetchJob (cron, every 5 minutes)
  -> FetchNewsFeedJob, one per source whose `every` minutes have passed (one HTTP call)
       News::Client  -> NewsFeedParser -> NewsArticleImporter -> news_articles
  -> ClassifyNewsArticleJob, one per new or changed article (database only)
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

## Who an article is about

`ClassifyNewsArticleJob` (queued after each fetch) runs `NewsClassification` (rules in `app/lib/news_matching/`) on the
headline and summary and stores the links at or above the threshold in `deputy_news_articles` /
`party_news_articles`, with the score, the matched words and the classifier version. Precision comes first: linking
the wrong person to a story is worse than missing it.

- **Deputies** of the current legislature, by parliamentary, electoral and civil name (accents ignored, capitals
  required). A name alone is not enough: it needs a title ("deputado"), a party-state mark ("(PT-SP)") or context
  (Câmara, the party, the state). Another state in the mark, another office ("senador", "vereador"), "ex-deputado",
  a suffix ("Filho") or a namesake without party or state prevent the link. A single-word name needs the title or mark.
- **Parties** only when they are the subject (in the headline, "bancada do X", "partido X", or named twice), not when
  they describe a person ("deputado do PL"). Identifiers that are also words need "partido", "bancada"...
- **Aliases** and ambiguous parties are in `config/news_aliases.yml`.
- An article about nobody is deleted; only the SHA-256 of its URL stays (`news_skipped_urls`). A changed headline is
  classified again. Nothing is classified while no deputies are stored.
- After changing the rules or aliases, bump `NewsClassification::VERSION` and run `rails news:reclassify` (only the
  stored articles can be reclassified).

## Correcting a mistake

Each story on a page has an "Avisar erro" button (a plain form, works without JavaScript). It posts the article and
deputy or party ids to `NewsReportsController`, which is rate limited and stores nothing; `ReportNewsLinkJob` turns
it into a Sentry warning (fingerprint `news-link-report` + ids), outside the request so nothing about the visitor
goes with it. Check the link and, if it is wrong:

```sh
rails news:hide URL=https://... DEPUTY=<Câmara id>    # or PARTY=<identifier>, or neither to hide the article
rails news:unhide URL=https://... DEPUTY=<Câmara id>
```

A hidden link stays hidden through reclassification.

## Retention

Linked articles are kept for good (owner's decision, December 2026): there is no cleanup job.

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
