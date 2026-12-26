# Google Analytics (GA4)

Used to see how the site is used: visits, top pages, and which deputies' pages people open. Off unless the
`GA_MEASUREMENT_ID` setting is present, so it stays off in development and test.

## Setup

1. At <https://analytics.google.com>, create a GA4 property with a **web** data stream for the site.
2. In the property's settings:
   - **Data stream → Enhanced measurement: off.** Left on, Google collects page views, site searches and clicks on
     its own, outside the rules below.
   - **Data collection → Google signals: off.**
   - **Data retention: 2 months.** The privacy policy says so (`legal.privacy.third_parties.analytics_html`): change
     both together.
3. Accept Google's data processing terms (Admin → Account settings).
4. Set the GitHub variable `GA_MEASUREMENT_ID` (`G-XXXXXXXXXX`) and [run the Deploy workflow](deploy.md).

## What the site does

- Nothing is requested from Google and no cookie is stored until the visitor accepts (`CookieConsent`). Whoever had
  accepted before analytics was configured is asked again. Declining removes the cookies and stops the script.
- The script is loaded by `app/javascript/controllers/analytics_controller.js` (no inline snippet, which the
  Content-Security-Policy would block).
- Page views are sent by us, with the address stripped of its query string (search terms, filters) and fragment.
  Other sites are named as referrers only by their origin. Error pages are not counted.
- Google signals and ad personalisation are off. Cookies last a year and are not extended by new visits.
- Never send personal data in events (CLAUDE.md, rule 7): no search terms, no CPF, no supplier ids.
