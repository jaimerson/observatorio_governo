# The Câmara API: throttling and gotchas

Source of truth: the Swagger spec, <https://dadosabertos.camara.leg.br/api/v2/api-docs>. Nothing here
replaces it; this is what the spec doesn't say.

## How we call it

Only `Camara::Client` talks to the API, and only from Sidekiq jobs (`include CamaraApi`) or rake tasks
(`Camara::Patiently`). Never in a web request. One job makes one API call.

Every call goes through, in order:

1. **`Camara::Throttle`** (Redis, GCRA, shared by every process). Defaults: **10 requests/second, burst 10**
   (`CAMARA_RATE_PER_SECOND`, `CAMARA_BURST`). When the budget is spent the client raises `Camara::Throttled`
   instead of sleeping. A job asks for a place in line (`reserve`): it gets the time of its turn, re-enqueues
   itself for then, and goes straight through. A reservation counts only within `RESERVATION_GRACE` (2 s) of its
   time, so jobs waiting through a restart or an outage can't all fire at once. The longest line is 120 s.
2. **`Camara::CircuitBreaker`** (Redis). After a 429, a 5xx or a network failure every worker backs off
   (30 s, doubling to 15 min, or the 429's `Retry-After` if longer), one probe is let through, and a success
   resumes normal traffic. The client raises `Camara::CircuitOpen`, handled like `Throttled`.
   Sentry hears of it through `IssueReporter` (once the failures persist: `CAMARA_ALERT_AFTER`, default 5).

Every call is logged as `camara_api path= outcome= ms=` (`request.camara` instrumentation).

`Throttled` and `CircuitOpen` re-enqueue the job without using up its retries. Other `Camara::Error`s are
retried with backoff (6 attempts), then the job's `give_up` runs.

**Photos** (`urlFoto`, on www.camara.leg.br, not the API) are missing for many deputies: the address answers 404.
`CheckDeputyPhotoJob` sends a HEAD after each fetch of a deputy's details and keeps `deputies.photo_available`. It
shares the throttle but has its own circuit breaker.

## Limits we measured

- 2 requests/s: no errors. 10 requests/s for about two hours (2,900 calls/min): no 429, latency about 0.4 s.
  We default to 10/s; lower it with the env vars if the API starts to complain.
- The API answers **429 on every endpoint for about 2 minutes** after we hammer it (for example after a restart
  released a pile of jobs at once). Every response carries `retry-after: 30`, whatever the status.
- Some `/despesas` months answer **504 after about 15 s** (our read timeout) every time. That month is marked
  failed (`expense_months.failed_at`) and skipped for 6 hours; the deputy's other months carry on.

## Endpoint gotchas

- **Votes** have no per-deputy endpoint. `/votacoes` lists votings (at most **three months per request**, so we go
  month by month; data goes back to 1999) and `/votacoes/{id}/votos` has everyone's vote in one voting, so the
  work is per voting, shared by all deputies (`FetchVotingsJob` -> `FetchVotingVotesJob` -> `FetchVotingDetailJob`).
  Only nominal votings have votes; most answer an empty list and some answer **404**, which the client treats as
  "no votes". The bills voted on are in `/votacoes/{id}` (`proposicoesAfetadas`); they go into `propositions`,
  one row per bill (unique `external_id`), linked through `voting_propositions`. Ids look like `2579088-31`.

- Some parties in the all-time list of `/partidos` (e.g. 37999, `PSB*`) answer **404** on `/partidos/{id}` and
  `/partidos/{id}/membros`; a party that merely had no members answers an empty list. The client treats a 404 on the
  members as empty, so the list is marked as fetched and not asked for again.

- `/deputados` **without filters is who is in office at the time of the request**. Everyone else we come across
  (voters, authors, members of a legislature) is fetched one by one from `/deputados/{id}`, whose `ultimoStatus`
  has a null `uriPartido` (match `siglaPartido`). `unknown_deputies` remembers them until then.
- `/proposicoes/{id}/autores`: not paginated; only authors with a `/deputados/N` URI are deputies.
- `/deputados/{id}/despesas`: at most 100 per page. Older months come back **empty unless you pass
  `idLegislatura`**. Spending is `valorDocumento - valorGlosa`. Data starts in 2009.
- A bill's status isn't in the list: it needs `/proposicoes/{id}`. About 300 old bills genuinely have no status.
  "Approved" is status 1140 (became law) plus 926 ("Aguardando Apreciação pelo Senado", already approved by the Câmara).
- `/deputados/{id}/historico` is **incomplete for older mandates** (some start only in 2023). Use
  `/deputados?idLegislatura=N`, which lists every deputy of a legislature (ids are consistent across legislatures),
  to know when someone served: that is `legislature_memberships`.
- The deputies' CPF is published and stored, but never rendered, indexed or logged. Spending lines keep the
  supplier's name and CNPJ/CPF (`cnpjCpfFornecedor`, digits only); the number is never rendered, indexed or logged.
- `/deputados/{id}/historico` also gives the **party over time** (`siglaPartido`, `uriPartido` on every entry), kept
  in `party_memberships`. Every past legislature has a "Partido no início da legislatura" entry dated at the start of
  the current one, so entries dated outside their own legislature are ignored. Old mandates are often missing, and
  renamed parties keep the old abbreviation. What isn't covered stays unattributed. Votes carry their own party.
- `/partidos/{id}`: `totalMembros` and `totalPosse` are strings, and `numeroEleitoral` was `null` on the parties we
  checked (December 2026), so pages show it only when it comes.

**Parties.** `GET /partidos` without dates lists only parties with deputies now (about 20); with `dataInicio`/`dataFim`,
all that ever had any (about 100), renamed ones included. `status.situacao` does not say whether a party exists (Ativo,
Inativo, Extinto or empty), so we go by the current list (`parties.seated`). A party gone from it still names its last
leader.

**Bills by id.** `GET /proposicoes?id=a,b,...` returns `dataApresentacao` with the time, but answers 503 to 100 ids
at once: ask for 50 (`Proposition::IDS_PER_REQUEST`).
