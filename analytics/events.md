# StockHODL — event catalogue

- **App id:** stockhodl
- **Wrapper:** ios/StockHODL/Telemetry/Telemetry.swift → src/app/api/mobile/v1/events/route.ts → PostHog
- **Key:** POSTHOG_PROJECT_KEY (server env; empty = off)
- **Platforms:** ios, macos, server

Every event carries `app` (set by the server), `app_version`, `platform`
(`ios` | `macos`) and `build` (`debug` | `release`). The id is anonymous: the
server sends `sha256(salt + account id)`, never the account id or the email,
and creates no person profile. No event carries a ticker, an amount, a
price, a quantity, a name, an email, a portfolio name, a note, search text or
a URL. `error_kind` is one of `unauthorized`, `rejected`, `server`, `network`,
`decoding`, `no_session_token`, `cancelled`, `other`, `unknown` (plus
`rate_limited`, `image_too_large`, `image_unreadable` for imports). The app
sends nothing in tests or when UserDefaults `telemetry.optOut` is true.

## Events

| Event | When it fires | Properties | Question it answers | Status |
|---|---|---|---|---|
| `app_opened` | The root view first appears (a cold launch) | — | How often is the app launched, per version and platform? | live |
| `app_backgrounded` | The scene goes to the background | — | How long and how often are sessions? | live |
| `screen_viewed` | The screen on top changes: a tab switch, a push or a pop (RootView, once) | `screen` (tab or route case name) | Which screens are used, and which never are? | live |
| `screen_refreshed` | Pull to refresh on a screen | `screen` | Where do people not trust what is on screen? | live |
| `deep_link_opened` | A URL-scheme open or a notification tap | `source` (`url` \| `notification`), `destination` (case name) | Do notifications and widgets bring people in? | live |
| `search_opened` | The symbol search sheet opens | — | Is search how people reach stocks? | live |
| `instrument_opened` | A stock's page becomes the top screen | `source` (previous screen) | Where do people open a stock from? | live |
| `sign_in_started` | Sign-in begins | `method` (`passkey` \| `password`) | How often does sign-in start? | live |
| `sign_in_succeeded` | A session is stored | `method` | Does sign-in work? | live |
| `sign_in_cancelled` | The passkey sheet is closed | `method` | Is the passkey sheet confusing? | live |
| `sign_in_failed` | Sign-in fails | `method`, `error_kind` | Why does sign-in fail? | live |
| `signed_out` | The user signs out | — | How often do people sign out? | live |
| `session_restored` | The launch-time session check ends | `outcome` (`valid` \| `rejected` \| `no_token` \| `offline_kept` \| `failed`) | How often does a launch lose its session? | live |
| `passkey_added` | A new passkey is enrolled | — | Do people add a backup passkey? | live |
| `passkey_removed` | A passkey is removed | — | Are passkeys being pruned? | live |
| `transaction_created` | A new transaction is saved | `side` (`buy` \| `sell`), `from_import` | How many trades are logged, and how many by screenshot? | live |
| `transaction_updated` | An existing transaction is saved | `side`, `from_import` | How often are trades corrected? | live |
| `transaction_save_failed` | Saving a transaction fails | `side`, `from_import`, `error_kind` | Why do transaction saves fail? | live |
| `transaction_deleted` | A transaction is deleted | `screen` (`transactions` \| `instrument`) | Where are trades deleted from? | live |
| `screenshot_import_started` | A screenshot is sent to be read | `kind` (`transaction` \| `option`) | Is screenshot import used? | live |
| `screenshot_import_succeeded` | A screenshot was read | `kind` | How often does a read work? | live |
| `screenshot_import_failed` | A screenshot read fails | `kind`, `error_kind` | Why do screenshot reads fail? | live |
| `option_created` | A new option lot is saved | `from_import` | How many option lots are logged? | live |
| `option_updated` | An option lot is edited | `from_import` | How often are option lots corrected? | live |
| `option_save_failed` | Saving an option lot fails | `from_import` | Do option saves fail? | live |
| `option_removed` | An option lot is removed | — | How often are option lots removed? | live |
| `watchlist_item_added` | A stock is added to the watchlist | `source` (`watchlist` \| `search` \| `instrument`) | Where do people watch stocks from? | live |
| `watchlist_item_removed` | A stock is removed from the watchlist | `source` (`watchlist` \| `instrument`) | Is the watchlist pruned? | live |
| `portfolio_created` | A portfolio is created | — | Do people use more than one portfolio? | live |
| `portfolio_renamed` | A portfolio is renamed | — | Are portfolios managed after creation? | live |
| `portfolio_reordered` | A portfolio is moved one slot | — | Does portfolio order matter to people? | live |
| `portfolio_deleted` | A portfolio is deleted | — | Are portfolios abandoned? | live |
| `portfolio_scope_changed` | A different scope chip is tapped | `is_all` | Do people look at one portfolio or all? | live |
| `chart_range_changed` | A different chart range is tapped | `chart`, `range` (`1D`, `1M`, `YTD`, …) | Which ranges matter, on which charts? | live |
| `chart_scrubbed` | A press-and-hold scrub engages on a compact chart | `chart` (`holding_day` \| `dashboard_day`) | Is chart scrubbing discovered? | live |
| `list_sorted` | A different sort is picked | `list`, `sort` (case name) | Which orderings do people want? | live |
| `price_target_created` | A price target is set | — | Are price targets used? | live |
| `price_target_deleted` | A price target is removed | — | Are price targets kept? | live |
| `dividend_saved` | A dividend is saved | `is_edit` | Are dividends entered or corrected by hand? | live |
| `dividend_deleted` | A dividend is deleted | — | Does the vendor feed bring in wrong rows? | live |
| `dividends_synced` | The vendor dividend refresh ends | `ok` | Does the dividend feed work? | live |
| `allocation_targets_saved` | Allocation targets are saved | `row_count` | Is the allocation feature used? | live |
| `day_report_navigated` | Previous or next day on the day report | `direction` (`previous` \| `next`) | Do people read past day reports? | live |
| `performance_month_changed` | Previous or next month on Performance | `direction` | Do people look back further than this month? | live |
| `notification_pref_changed` | A notification switch is flipped | `pref` (`price_alerts` \| `daily_summary` \| `day_reports`), `enabled` | Which notifications do people want? | live |
| `push_permission_result` | The OS permission prompt is answered | `granted` | Do people allow notifications? | live |
| `data_refresh_failed` | A screen's data load fails (at most once per screen per 5 min) | `screen`, `error_kind` | Which screens fail to load, and why? | live |
| `empty_state_viewed` | An empty-state view appears | `screen` | Which screens are seen empty? Needs a screen name on `EmptyState`. | planned |
| `api_error_returned` | A mobile route answers 4xx/5xx (server-side) | `route`, `status` | Which routes fail? Needs a seam outside the pure `jsonError`. | planned |
