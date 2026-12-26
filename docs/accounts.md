# Accounts

Optional. A visitor signs in with Google or with a 6-digit code sent by e-mail; there are no passwords. A method that
isn't configured has no button and its routes do nothing.

## What is stored
`users`: full name, e-mail, Google's subject id (Google users), our own session token (encrypted; no Google token is
kept) and when, and to which text, they agreed to us storing who they follow. `login_codes`: a sign-in waiting for
its code (address and name encrypted, a keyed digest of the code), erased when used or an hour or so after expiring.

One verified address is one account, however it was proven. Deleting the account (`/conta`) removes the row.

## Cookies
- `login`: encrypted, `HttpOnly`, `SameSite=Lax`, `Secure`, 30 days. Set on signing in. Signing out changes the token,
  which signs the person out on every device.
- `signin`: the Rails session, only on the sign-in and account pages (form protection, the Google round trip, the
  address a code went to). Public pages must never read or write the session, or anonymous visitors would get it.

## Codes
6 random digits, valid 10 minutes, once, at most 5 wrong tries; a new one cancels the old one. Requests and tries are
rate limited per visitor and per address. The answer never says whether an account exists. The code is made inside
`SendLoginCodeJob`, so job arguments hold only a row id. Action Mailer's logger is off.

A side effect of the per-address limit: somebody can use up an address's 5 codes an hour and delay its owner.

## Setting up production
All in the `app` Secret (both deployments load it), then restart them.

**E-mail** (any SMTP provider): `SMTP_ADDRESS` (turns it on), `SMTP_PORT` (587), `SMTP_USERNAME`, `SMTP_PASSWORD`,
`SMTP_AUTHENTICATION` (`plain`). Mail is sent from `noreply@` the first host of `APP_HOST`; set up SPF/DKIM for that
domain with the provider.

**Google**: in the Google Cloud console create an OAuth consent screen (scopes `openid`, `email`, `profile` only) and
an OAuth client of type "Web application" with the redirect URI `https://<host>/auth/google_oauth2/callback` for each
host of `APP_HOST`. Put its id and secret in `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET`.

**Encryption keys** are derived from `secret_key_base` unless `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`,
`..._DETERMINISTIC_KEY` and `..._KEY_DERIVATION_SALT` are set.

## Development
No Google. `bin/rails db:seed` creates three made-up users (`script/sample_users.sql`, also what the development
database dump gets), and `/entrar` offers to sign in as any of them. The e-mail flow works too: mails are written to
`tmp/mails`, never sent.
