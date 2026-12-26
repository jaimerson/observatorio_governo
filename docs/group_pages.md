# Party and state pages

`/partidos`, `/partidos/{id}`, `/estados` and `/estados/{uf}` read only from our database.

- "Sitting deputies" are those with `situacao` "Exercício".
- **Parties:** spending and bills count for the party the deputy was in on the date of each thing
  (`PartyAttribution`, from `party_memberships`). Dates the history doesn't cover count for no party.
- **States:** the bench is whoever sits for the state today; spending and bills are those of these deputies.
- Spending covers the current legislature. The history is fetched gradually, so the card says for how many sitting
  deputies it is complete. It is cached for an hour.
- Vote alignment and bench voting are not computed yet: they show as "Em breve".
