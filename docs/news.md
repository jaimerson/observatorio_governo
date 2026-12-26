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

## How good it is

`rails news:evaluate` runs the rules on the hand-labelled articles of `data/news_evaluation` (read its README: the
labels are Claude's, not yet reviewed by a person). Rules `rules-2`, December 2026:

| Sample | Names | Links made | Right | Precision | Mentions | Found | Recall |
|---|---|---|---|---|---|---|---|
| feed summaries (what production sees) | rare | 7 | 7 | 100% | 13 | 7 | 54% |
| | common surname | 0 | 0 | - | 1 | 0 | 0% |
| | one word | 0 | 0 | - | 0 | 0 | - |
| | party | 1 | 1 | 100% | 1 | 1 | 100% |
| Agência Câmara text (supplement, easy) | rare | 131 | 131 | 100% | 132 | 131 | 99% |
| | common surname | 19 | 19 | 100% | 19 | 19 | 100% |
| | one word | 4 | 4 | 100% | 4 | 4 | 100% |
| | party | 0 | 0 | - | 9 | 0 | 0% |

**Read these with care.** 7 right out of 7 does not show that precision is high: with so few, the true figure could
well be around 65% (95% interval). The supplement is large but written in the one style the rules handle best. The
rules were also adjusted on this same sample (the "Psol" spelling and one party rule), so it is not a held-out test.
The misses are mostly surname or first name alone ("Motta", "Gleisi"), and parties listed one after another.

### No machine-learning stage yet

The plan was rules to propose candidates, then a small classifier. The labelled set has almost no wrong candidates (3 in
the first pass: one homonym, two passing party mentions), so there is nothing to learn from: a model would only
memorise "link everything". Revisit when production has collected more, above all wrong links reported by readers;
label them into this set and compare any model with the rules on it.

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

## Adding or disabling a source

Add an entry to `config/news_sources.yml` (the file explains the fields) and deploy. Before adding one, check that
`robots.txt` allows the feed's path and that the outlet's terms don't forbid linking to its headlines. Use the
final URL: a redirect to another host is refused. `enabled: false` stops fetching; stored articles stay. The
privacy policy lists the enabled outlets by itself.

## Retention

Articles are kept for good (owner's decision, December 2026): there is no cleanup job.

## Terms of use

Read on 2026-12-26, with an automated page reader: check the exact wording in a browser before relying on a quote.
"Forbidden" means a general clause on copying, linking or automated collection covers what we do; none of the pages
names RSS or headlines. Forbidden outlets are `enabled: false` until they give written permission. "Unclear" and
"could not be read" stay enabled.

Agência Senado's permission has a condition that applies to us: its news must not be used for commercial or
political-ideological ends. Anything that would turn the site that way (ads, campaigning) means disabling it.

| Outlet | Read | What it says | Verdict |
|---|---|---|---|
| Agência Câmara | [RSS page](https://www.camara.leg.br/noticias/rss), [terms](https://www2.camara.leg.br/termo-de-uso-e-politica-de-privacidade) | Public domain; free to reproduce with credit | allowed |
| Agência Senado | [use policy](https://www12.senado.leg.br/noticias/politica-de-uso), [copyright guide](https://www12.senado.leg.br/manualdecomunicacao/guia-de-direitos-autorais) | Reproduce unaltered with credit. **Condition to respect: no commercial or political-ideological use** | allowed |
| Poder360 | nothing (the site refuses the reader used) | | could not be read |
| Congresso em Foco | [terms](https://www.congressoemfoco.com.br/termos-de-uso), [RSS](https://www.congressoemfoco.com.br/rss) | The terms page is only a privacy policy; the feed has a copyright line and no conditions | unclear |
| JOTA | [terms](https://portal.jota.info/termos-de-uso) | CC BY-NC-ND (copy with credit and link, non-commercial); also bans automated devices that monitor or copy content, and AI training | forbidden |
| CartaCapital | [terms and privacy](https://www.cartacapital.com.br/termos-de-uso-e-privacidade/) | Privacy and cookies only; footer says all rights reserved | unclear |
| Correio Braziliense | [terms](https://www.correiobraziliense.com.br/termos-de-uso/) | Forbids reproduction, distribution or any unauthorised use; feeds and links not mentioned | forbidden |
| Estadão | nothing (the site refuses the reader used); reported to be at [termo-de-uso](https://www.estadao.com.br/termo-de-uso) | | could not be read |
| O Globo | [terms, May 2021](https://editoraglobo.my.site.com/assinante/resource/1621865561000/Termo_de_Uso_O_Globo) (may not be current) | No automated collection or "frames or links" without permission; personal use only | forbidden |
| Valor Econômico | website terms not read; [Editora Globo app terms](https://s3.glbimg.com/v1/AUTH_9bc62c204a814c0fb1705a5180aa5999/docs/globo-mais/TermodeUsoGloboMais_produtosdigitais_EG202205.html) include Valor and forbid automated collection and links to app content | | forbidden (the group's other outlets and its app terms forbid it) |
| G1 | [globo.com security policy, Dec. 2020](https://ajuda.globo/cartolafc/faq/politica-de-seguranca.ghtml) (group-wide; G1's own page not read) | Personal, non-commercial viewing; no data collection except by public search engines | forbidden |
| Gazeta do Povo | [terms](https://www.gazetadopovo.com.br/termos-de-uso/) | No robots or automated collection without authorisation; no publishing content through frames or links | forbidden |

## What was checked (December 2026)

| Outlet | Note |
|---|---|
| Poder360 | General feed: the Congress section has none. 10 items, so fetched often |
| Agência Câmara | Politics feed, 10 items |
| Agência Senado | The URL needs `/RSS` |
| Estadão, Gazeta do Povo | `robots.txt` blocks named AI crawlers (not us); the feed paths are allowed |
| O Globo, Valor, G1 | The description carries the article's whole text; we cut it |
