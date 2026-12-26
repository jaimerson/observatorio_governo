# Labelled articles for the news classifier

**Labelled by Claude (an AI), not by a person. Treat the labels as a proposal until somebody has reviewed them.**

- `articles.json`: one entry per article, with the text the classifier sees and `mentions`: the deputies (Câmara id) and
  parties (identifier) it names, `about: true` if the article should be linked to them.
- `roster.json`: the deputies and parties as of 2026-12-26 (names, party, state, as the Câmara publishes them), so the
  evaluation needs no database.
- Run `rails news:evaluate`. `spec/lib/news_evaluation_spec.rb` fails if the rules start making a wrong link.

## How it was built (2026-12-26)

- `feed_summary`: every article the enabled feeds listed that day (211: Agência Câmara, Agência Senado, Poder360,
  Congresso em Foco, CartaCapital, Estadão), read one by one. Only those that name a deputy or party the rules
  proposed or missed are kept. This is what production sees.
- `camara_text`: a supplement from Agência Câmara's own text (public domain, credit: Agência Câmara Notícias), cut at
  1,000 characters. **Production does not see this**, and it is the easy case: nearly every name is written
  "deputado Fulano (PT-SP)". Only the rules' candidates were labelled here, so its recall says little.

Titles and summaries belong to their outlets and are kept only for this evaluation. Outlets whose terms forbid
reuse are not in it.

## Label meaning

A deputy is `about: true` when the text refers to that person (not a homonym) as someone who acts or is discussed. A
party is `about: true` when the party itself is a subject, not when it only describes a person ("deputado do PT").
