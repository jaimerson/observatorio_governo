# Party and state pages

`/partidos`, `/partidos/{id}`, `/estados` and `/estados/{uf}` read only from our database.

- "Sitting deputies" are those with `situacao` "Exercício".
- **Parties:** spending and bills count for the party the deputy was in on the date of each thing
  (`PartyAttribution`, from `party_memberships`). Dates the history doesn't cover count for no party.
- **States:** the bench is whoever sits for the state today; spending and bills are those of these deputies.
- Spending covers the current legislature. The history is fetched gradually, so the card says for how many sitting
  deputies it is complete. It is cached for an hour.
- Vote alignment and bench voting are not computed yet: they show as "Em breve".

## Party history
Only the **size of the bench** per legislature (since the 52nd), from `/partidos/{id}/membros`
(`party_legislature_members`): everyone who was in the party at some point, substitutes included, asked under each of
the party's ids. Every list read to its last page is noted
(`party_member_fetches`, empty ones too): the daily pass asks for the current legislature and whatever is still missing. Checked in December 2026, the API offers
no more history than that: `/partidos/{id}/lideres` lists only the current legislature's leadership, and past blocs'
`/blocos/{id}/partidos` came back empty (and current ones carry the bloc's id in place of the parties').
