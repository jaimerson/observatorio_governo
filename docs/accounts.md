# Accounts

Optional. A visitor signs in with Google; there are no passwords. Without `GOOGLE_CLIENT_ID` and
`GOOGLE_CLIENT_SECRET` there is no button or link, so the code is safe to deploy before Google is set up. (Sign-in
with a code by e-mail is a later step, #55; `google_uid` is nullable so it can be added.)

## What is stored
`users`: full name, e-mail, Google's subject id, our own session token (encrypted; no Google token is kept) and when,
and to which text, they agreed to us storing who they follow. The account is created only after Google's answer, is
recognised by the subject id (never by the address, which can change hands), and is kept until its owner deletes it on
`/conta`, which removes the row.

## Cookies
- `login`: encrypted, `HttpOnly`, `SameSite=Lax`, `Secure`, 30 days. Set on signing in. Signing out changes the token,
  which signs the person out on every device.
- `signin`: the Rails session, on the sign-in and account pages (form protection, the Google round trip). Anonymous
  visitors must never get it: a page they can see must not read or write the session.

## For features that need a signed-in person
- `before_action :require_user` sends anyone else to `/entrar`; `current_user` is `nil` for visitors and costs them no
  query. `/entrar?volta=` brings the visitor back after signing in (our own paths only).
- Before storing anything about who somebody follows, check `current_user.follows_consent?`; if false, ask, and call
  `current_user.give_follows_consent!` on an explicit yes.
- `User#withdraw_follows_consent!` must delete what was followed, and so must deleting the account; add those tables to
  `script/obfuscate.sql` too. When the consent text changes in substance, bump `User::FOLLOWS_CONSENT_VERSION`.
- A form (`button_to`) writes the session for its protection token: render one for signed-in people only.
- A page that shows something about the person: `before_action :private_page`.

## Setting up production
In the Google Cloud console create an OAuth consent screen (scopes `openid`, `email`, `profile` only) and an OAuth
client of type "Web application" with the redirect URI `https://<host>/auth/google_oauth2/callback` for each host of
`APP_HOST`. Put its id and secret in `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` in the `app` Secret and restart the
deployments (or run the deploy workflow).

**Encryption keys** are derived from `secret_key_base` unless `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY` and
`ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` are set.

## Development
No Google. `bin/rails db:seed` creates three made-up users (`script/sample_users.sql`, also what the development
database dump gets), and `/entrar` offers to sign in as any of them.

## Follows
Deputies, parties and states (`follows`), each with a button on its page. The first follow asks for consent if it wasn't
given at sign-up; withdrawing it, or deleting the account, deletes the follows. What is followed travels in the request
body, filtered from the logs (`alvo*`), never in a URL; the request log still shows that somebody posted to `/seguir`
and which page they were sent back to. Never show follows to anyone but their owner. After signing in from a Follow
button the visitor returns to the page (`?volta=`, our own paths only).

## Feed
Signed in, the home page is a feed of the last 12 months, newest first by when things happened, with the tabs "Todos"
and "Seguindo" (the default once something is followed). `feed_items` is built from our own tables by
`RefreshFeedJob` (every 10 minutes, and in full once a day), so new things show up within about 10 minutes. Following
a party means the events of whoever was in it **when they happened** (`party_memberships`), plus news naming the party;
following a state means the events of the deputies who sit for it. Pages are keyset ("antes" = time and id of the last
item); the next one loads when scrolled into view, with a link as fallback.
