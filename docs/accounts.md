# Accounts

Optional. A visitor signs in with Google; there are no passwords. Without `GOOGLE_CLIENT_ID` and
`GOOGLE_CLIENT_SECRET` there is no button or link, so the code is safe to deploy before Google is set up. (Sign-in
with a code by e-mail is a later step, #55; `google_uid` is nullable so it can be added.)

## What is stored
`users`: full name, e-mail, Google's subject id, no Google token, and when,
and to which text, they agreed to us storing who they follow. The account is created only after Google's answer, is
recognised by the subject id (never by the address, which can change hands), and is kept until its owner deletes it on
`/conta`, which removes the row.

`user_sessions`: one row per signed-in device: the SHA-256 of its token (the token itself is only in the cookie), a
name taken from the User-Agent (`DeviceName`, "Firefox · Linux"; the User-Agent is not kept) and when it expires.
"Sair" removes this device's row; `/conta` lists the devices and can remove one, or all the others. Expired rows are
deleted at the next sign-in by anyone.

## Cookies
- `login`: encrypted, `HttpOnly`, `SameSite=Lax`, `Secure`, 30 days. Set on signing in; holds the id and token of this
  device's session.
- `signin`: the Rails session (form protection, the Google round trip). Anonymous visitors get it only on the sign-in
  and account pages: what they see of a public page must not read or write the session. Signed-in people also get it
  elsewhere, from the sign-out form in the header.

## For features that need a signed-in person
- `before_action :require_user` sends anyone else to `/entrar`; `current_user` is `nil` for visitors and costs them no
  query. There is no "return to where I was" yet: whoever adds one must accept local paths only.
- Before storing anything about who somebody follows, check `current_user.follows_consent?`; if false, ask, and call
  `current_user.give_follows_consent!` on an explicit yes.
- `User#withdraw_follows_consent!` must delete what was followed, and so must deleting the account; add those tables to
  `script/obfuscate.sql` too. When the consent text changes in substance, bump `User::FOLLOWS_CONSENT_VERSION`.
- A form (`button_to`) writes the session for its protection token: render one for signed-in people only.
- A page that shows something about the person: `before_action :private_page`.

## Setting up production
In the Google Cloud console create an OAuth consent screen (scopes `openid`, `email`, `profile` only) and an OAuth
client of type "Web application" with the redirect URI `https://<host>/auth/google_oauth2/callback` for each host of
`APP_HOST`. Set its id and secret as the GitHub secrets `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` on the
`production` environment: the deploy workflow applies them on the next deploy. To not wait for a merge,
[run the workflow](deploy.md#changed-a-secret-or-a-variable-run-the-workflow) by hand.

A server set up before accounts also needs `kubectl apply -f k8s/platform/10-rbac.yml`, once, as root
([deploy.md](deploy.md#the-ci-deploy-user)); without it the deploy only warns and there is no sign-in.

## Development
No Google. `bin/rails db:seed` creates three made-up users (`script/sample_users.sql`, also what the development
database dump gets), and `/entrar` offers to sign in as any of them.
