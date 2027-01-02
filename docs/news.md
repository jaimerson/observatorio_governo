# News from the outlets' feeds

We read the RSS/Atom feeds listed in `config/news_sources.yml` and keep, for each article, the headline, the link,
the date and a summary or the article's text, and list them on `/noticias`, newest first. Readers get headline, outlet, date, the
feed's short summary and a link to the original; never the full text. Pictures are shown only for the outlets that
allow it (see Pictures).

The summary is the feed's own (`description`, `summary`, `subtitle`), as plain text cut between words at 300
characters, with an ellipsis. **When an item only carries the article's text, readers get the headline alone**: the
full text is never shown or excerpted. That covers items without a summary, sources marked `summaries: false` (Agência
Senado and Agência Brasil put the whole article in `description`) and any "summary" over 1,000 characters. Those rows
have `headline_only` set and no `description`.

Whenever a feed sends the article's text (`content:encoded`, `atom:content`, or a `description` that is the article),
it is kept in `full_text` (up to 50,000 characters), to work out later who the article is about (issue #62). It is never
shown: `NewsIndex` doesn't even select it.
Article pages are never fetched.

`/noticias` pages by "older than this article" (`?antes=<id>`, `NewsIndex`), so new arrivals don't repeat entries. The
link works without JavaScript; `infinite_scroll_controller.js` follows it as the reader approaches the end.

## Pictures

A source with `image_hosts` (Agência Câmara, Agência Brasil, Agência Senado: their terms allow reuse with credit) has
its articles' picture URL stored (`image_url`, `image_credit`) and shown beside the text. The file is never copied:
readers load it from the outlet, so each host must be in the Content-Security-Policy (a spec checks).

- Where the picture comes from: `imagem-destaque` (Agência Brasil), Media RSS or an image enclosure, else the first
  `<img>` of the article's markup (`content:encoded`). Only https URLs on the source's `image_hosts`.
- Credit: `media:credit`, or the Câmara's `midia-creditos` beside the picture. Otherwise the outlet's name. Agência
  Brasil has no photo credit field (`dc:creator` is the reporter), so its pictures are credited to the outlet, even
  when a partner (e.g. a news agency) took them.
- Agência Senado's feed had no pictures in January 2027.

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

Add an entry to `config/news_sources.yml` (the file explains the fields) and deploy. Before adding one, check that the
feed is about politics (for a general feed, list its politics `sections`), that `robots.txt` allows its path and that
the outlet's terms don't forbid the use. Use the final URL: a redirect to another host is refused. `enabled: false`
stops fetching and `/noticias` keeps what was stored; removing the entry also hides its articles. The privacy policy
lists the enabled outlets by itself.

## Retention

Articles are kept for good (owner's decision, December 2026): there is no cleanup job.

## Terms of use

Terms were read between 2026-12-26 and 2026-12-29 with an automated page reader, which some sites refuse; where it says
"owner", the project's owner judged them on 2026-12-29. "Forbidden" means a general clause on copying, linking or
automated collection covers what we do. Anything that would make the site commercial or partisan (ads, campaigning)
means reviewing this list: Agência Senado and others allow only non-commercial use.

| Listed outlet | What the terms say |
|---|---|
| Agência Câmara | [Public domain](https://www.camara.leg.br/noticias/rss), free to reproduce with credit |
| Agência Brasil | [Reproduction with the source named](https://agenciabrasil.ebc.com.br/sobre); the [portal terms](https://www.ebc.com.br/termos-de-uso-e-condicoes-gerais-do-portal-da-ebc) say personal, non-commercial use |
| Agência Senado | [Unaltered reproduction with credit, no commercial or political-ideological use](https://www12.senado.leg.br/noticias/politica-de-uso); headlines shown only |
| Poder360, Estadão | the site refuses the reader used |
| Congresso em Foco | [Privacy policy only](https://www.congressoemfoco.com.br/termos-de-uso); the feed has a copyright line |
| Folha, Veja, Intercept Brasil | allowed (owner) |

Not listed, so that nobody adds them again without permission:

| Outlet | Why |
|---|---|
| JOTA, Correio Braziliense, O Globo, Valor, G1, Gazeta do Povo | terms forbid this use |
| Metrópoles, CNN Brasil, Nexo, Agência Pública | terms forbid this use |
| BBC News Brasil, UOL | no free use of the feed (owner) |
| CartaCapital | removed in January 2027: Cloudflare answers our client with a bot challenge (403, `cf-mitigated: challenge`), also on `robots.txt`, which we don't work around |

## What was checked (December 2026)

| Outlet | Note |
|---|---|
| Poder360 | General feed: only the government, Congress, elections, justice and polls sections are kept |
| Intercept Brasil | General feed: only items in the "Poder" category are kept |
| Agência Câmara, Agência Brasil | Politics feeds, 10 items each |
| Agência Senado | The URL needs `/RSS`; everything the Senate publishes |
| Folha | Politics section; links go through a redirector that the parser unwraps |
| Congresso em Foco | One general feed of a politics outlet: an occasional other story (a heat alert) gets through |
| Estadão | No summary, only the full text, so headlines shown only; `robots.txt` blocks named AI crawlers, not us |
