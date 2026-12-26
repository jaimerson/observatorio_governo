# AI summaries of the deputies

Each deputy page can show a short summary, written by Claude in pt-BR and English from our records and labelled
**IA ✨** / **AI ✨**. Off unless `ANTHROPIC_API_KEY` is set.

## How it works

- `StartAiSummariesJob` (daily, 12:00 São Paulo) starts a chain of `GenerateAiSummaryJob`, one deputy at a time,
  over the active ones (`Deputy.active`: in office or on temporary leave).
  A new start takes over from the previous chain (`AiSummaryRun`), so outages do not leave chains piling up.
- `DeputySummaryInputQuery` gathers what is sent: name, party, state, sex, legislature, a sample of authored bills
  and votes, and the spending of complete years. Only what the site already publishes.
- A deputy is skipped, at no cost, when those records, the prompt and the model are the same as last time.
- `Claude::Client` holds the prompt and the model (`claude-haiku-5-5`, or `AI_SUMMARY_MODEL`, which must support
  `effort` and structured outputs). Changing either rewrites every summary.
- `Claude::CircuitBreaker`: rate limits, server and network errors back off and retry. A rejected, expired or
  revoked key, or no credit (401, 402, 403), opens the circuit and reports to Sentry once; jobs wait until a probe
  succeeds.
- The summaries are not in the search index.

## Cost

Billed per token. Every answer's token counts are logged (`Claude usage: ...`) and the last ones are kept on the
deputy (`ai_summary_input_tokens`, `ai_summary_output_tokens`). The request is kept small (ten bills and ten votes,
cut to 250 characters each) and unchanged deputies are not sent. Measured with invented records at those limits: the
largest request is about 11,100 characters (1,400 of prompt, 9,700 of records). Expected order of magnitude with Haiku 5.5: about
US$14 a month if all 513 deputies changed every day, **assuming** 4,000 input and 1,000 output tokens each. That
is an estimate, not a measurement: `ai_summaries:sample` prints the real tokens, cost and monthly ceiling.

## Turning it on

1. Create an API key in the [Claude Console](https://platform.claude.com/) and set a monthly spend limit there.
   A Claude subscription's OAuth token (`claude setup-token`) may not be used for this: see
   [Anthropic's terms](https://code.claude.com/docs/en/legal-and-compliance).
2. **Review samples first**, on a machine with real data ([a development dump](backups.md)):
   `ANTHROPIC_API_KEY=... bin/rails ai_summaries:sample LIMIT=10` (or `IDS=1,2`). Nothing is saved. It also
   prints what each summary cost and the projected month.
3. Once, on the server, let the deploy user write the new Secret: `kubectl apply -f k8s/platform/10-rbac.yml`.
4. Add the GitHub **secret** `ANTHROPIC_API_KEY` to the `production` environment and deploy.
   From then on new summaries are published without review.

## Rotating or removing the key

To rotate: create the new key, replace the GitHub secret, deploy, then revoke the old key. To turn summaries off:
remove the GitHub secret, then `kubectl -n observatorio delete secret ai-credentials` and restart Sidekiq
(`kubectl -n observatorio rollout restart deploy/sidekiq`). Summaries already written stay on the pages.

## Hiding a summary

`kubectl -n observatorio exec deploy/sidekiq -- bundle exec rails "ai_summaries:hide[123]"` (the number at the
start of the deputy page's address) removes it from the page and stops rewriting it; `ai_summaries:show[123]`
brings it back.
