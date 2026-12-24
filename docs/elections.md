# Candidates and declared assets (TSE)

Every candidate of every election back to 2006 and the assets they declared when registering, from the Tribunal Superior Eleitoral's open data. A deputy's page charts the total
declared in each election; `/deputados/:id/bens-declarados[/:ano]` lists every asset, description included, of the
latest election or the year asked for.

Source: <https://dadosabertos.tse.jus.br/dataset/> (CKAN). There is **no query API**: each election is a pair of
ZIPs of CSVs on `cdn.tse.jus.br`, `consulta_cand_<year>.zip` (candidates) and `bem_candidato_<year>.zip` (assets).
The CSVs are ISO-8859-1, `;`-separated, with a decimal comma, and their columns drift between years (the importers
read by header name; `NR_ORDEM_CANDIDATO` became `NR_ORDEM_BEM_CANDIDATO` in 2014, for one).

## How it flows

```
FetchElectionFilesJob (weekly, Sunday 04:30; first run from a data migration)
  Tse::Client#files            the portal lists the ZIPs
  ElectionFilePlan.refresh     marks `election_files` pending: never imported, or a general election's file the TSE
                               has changed since (HEAD, Last-Modified)
ImportElectionFileJob          claims the next pending file, imports it, queues itself again until none is left
  ElectionFileImporter         download (streamed to disk, size checked) -> CandidacyImporter | AssetImporter
```

- **Only elections that have an assets file** (2006 on) are imported. The portal also lists candidates-only files for
  1994 to 2004: candidates without assets are of no use to us, so they are skipped.
- **One file at a time**, general elections first (newest first), a year's candidates before its assets.
- **General elections** (2006, 2010, ... 2026: president, governors, Senate, federal and state deputies) are checked
  again weekly, because the TSE regenerates their files as results and corrections come in. **Municipal** elections
  (2008, 2012, ...) are read again only when a deputy has been created since they were imported, since they are only
  searched for deputies' own candidacies.
- **Municipal files are huge** (about 460,000 candidates and 900,000 assets each). For those, only candidates whose
  CPF is a deputy's are stored: a deputy may have run for mayor or councillor. The rest is read and discarded.
- Idempotent: candidacies are upserted by `(election_year, state_abbreviation, sequential)` (in 2006 `SQ_CANDIDATO`
  repeats across states), assets by `(candidacy_id, order_number)`. After an assets file is read in full, lines it no
  longer has are removed (a corrected declaration), and each candidacy's `assets_total_cents` is recomputed (0 when it
  declared none; `nil` until the year's assets are imported, so a year never shows a made-up zero).
- A file that fails is retried with backoff, then reported to Sentry (`tse-import-gave-up`), marked failed, and the
  chain moves on. The next weekly run tries it again.

`bin/rails fetch:elections` does the same synchronously (`FORCE=1` imports everything again).

## Tying candidacies to deputies

`candidacies.cpf` (11 digits) is matched against `deputies.cpf`, setting `candidacies.deputy_id`: when a file is
imported (`Candidacy.link_deputies`), and again after the daily deputy details (`LinkCandidaciesJob`), which is when a
new deputy's CPF arrives. The match is by CPF only: names and ballot names are not reliable.

## What we store, and what we do not

Stored, for each candidacy: name, ballot name and number, office, state, municipality, party, situation, result, CPF.
For each asset: type, description, value. **Not stored**: e-mail, voter registration number, birth date, race, gender.

The candidates' CPF is kept only to tie candidacies to deputies (like `deputies.cpf`, a deliberate exception to rule 7
of CLAUDE.md): never render, index or log it (it is in `filter_parameters`). The development dump keeps only the
candidacies that are a deputy's own (`script/obfuscate.sql` deletes the others and their assets), so the CPFs and
declarations of private candidates never leave production. Asset descriptions are free text the candidate wrote (they can name a street or a
town); they are shown as received. A declared value is **what the candidate declared, usually the acquisition cost,
not a market value**; the pages say so.

## Sizing

Per general election: about 25,000 candidates and 90,000 asset lines. Municipal files add only the deputies' own.
An import reads a 5 MB ZIP in about 20 seconds; a municipal ZIP of 80 to 140 MB takes a few minutes and needs about
500 MB of temporary disk while its CSV is read (`Tempfile`, in the Sidekiq pod).
