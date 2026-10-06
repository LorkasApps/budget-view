---
title: Analytics (Analytics domain)
date: 2026-10-06
description: Monthly category report: rollup service, donut + tree table, month/account/direction filters, subtree drilldown; year mode broken down by month or by netted category; linear-regression forecast on the same rollup; item price trends with search + chart UI
---

# Analytics (Analytics domain)

Positions/bookings of a month aggregated into the category tree. `lib/features/analytics/`.

## Model — `domain/monthly_category_report.dart`
`enum ReportDirection { expenses, income }` — split follows the sign of the booking, never the category's placement.

**`MonthlyReportFilter`** — value-equal (it is the provider family key).

| Field | Type | Notes |
|-------|------|-------|
| `year` / `month` | int | |
| `accountUuid` | String? | `null` = all non-archived accounts |
| `direction` | `ReportDirection` | default `expenses` |

Named ctor `.of(DateTime)`, getter `monthStart`, and copies `shiftMonths(int)`, `withMonth(DateTime)`, `withAccount(String?)`, `withDirection(ReportDirection)`.

**`CategoryRow`** — `categoryUuid`, `name`, `iconName`, `colorHex`, `ownCents`, `rollupCents`, `depth`, `parentCategoryUuid`. All amounts are **magnitudes**; the direction already carries the sign. `ownCents` = units on the category itself, `rollupCents` = own + all descendants. `parentCategoryUuid` comes from the built tree, so a category whose parent is gone is promoted to top level instead of hiding its amounts.

**`MonthlyCategoryReport`** — `rows` (flat, every category with a non-zero rollup, sorted `rollupCents` DESC), `uncategorizedCents`, `totalCents` (everything in scope, including uncategorized). Helpers: `empty`, `isEmpty`, `categorizedCents`, `childrenOf(String? parentUuid)`, `hasChildren(uuid)`, `rowFor(uuid)`. Flat on purpose: the screen slices it per drilldown level.

`MonthlyReportPoint` — one month of a series: `year`, `month`, `report`, getter `monthStart`. Travels next to the report (not inside it) so `MonthlyCategoryReport.empty` can stay `const`.

## Result model — `domain/result_series.dart`
Income against expenses — the figure the direction filter can never show, since it shows one of the two at a time.

**`ResultFilter`** — value-equal (family key of `resultSeriesProvider`). `year`, `month` (**`null` = the whole calendar year**), `accountUuid` (`null` = all non-archived). Getters `isYear`, `anchorMonth` (`DateTime(year, month ?? 12)`) and `windowMonths` (`1` or `12`) map the mode onto `computeSeries`' anchor/window language, so that mapping lives in one place. Copy helper `withAccount`. **No `direction`** — a result covers both, and having it in the key would recompute on every direction tap.

**`MonthResult`** — `year`, `month`, `incomeCents`, `expenseCents` (both magnitudes, as the report carries them), `netCents` = income − expenses, getter `monthStart`. The subtraction is the only place a sign is made.

**`ResultSeries`** — `points` (oldest first) plus `incomeCents` / `expenseCents` / `netCents`, which **fold over the points**. A one-month series therefore answers with that month's own figures: month mode and year mode read the same three numbers through the same path and cannot disagree, and the year total is the sum of its rows by construction. `ResultSeries.empty` has no points and answers zero three times.

## Year category model — `domain/year_category_report.dart`
The same three figures as `ResultSeries`, keyed by category instead of by month. Both directions stand side by side here instead of being switched between, which is what lets a refund net against the expense it refunds — the figure neither directional tree can show on its own.

**`CategoryResultRow`** — `categoryUuid`, `name`, `parentCategoryUuid`, `ownIncomeCents`, `ownExpenseCents`, `rollupIncomeCents`, `rollupExpenseCents`, plus `netCents` (rollup income − rollup expense) and `ownNetCents`. The four amounts are magnitudes as the directional reports carry them; the subtraction is the only place a sign is made, as in `MonthResult`. `categoryUuid` and `name` are **both `null`** for the units without a usable category — that row sorts in by magnitude rather than being pinned first as it is in month mode, and the `Ohne Kategorie` label belongs to the view. No icon, colour or depth: the year breakdown is a table without a donut (ADR 0156).

**`YearCategoryReport`** — `rows`, flat and already sorted by `netCents.abs()` DESC. Helpers `childrenOf(String? parentUuid)`, `hasChildren(uuid)`, `rowFor(uuid)`, `isEmpty`. Flat for the same reason `MonthlyCategoryReport` is: the screen slices it per drilldown level. Keyed by `ResultFilter` with `month == null`, so no fourth filter class exists — a netted figure covers both directions, and that key already carries none.

## Service — `domain/monthly_category_report_service.dart`
`MonthlyCategoryReportService(transactionRepo, lineItemRepo, categoryRepo, accountRepo)`.

`Future<MonthlyCategoryReport> compute({required int year, required int month, String? accountUuid, required ReportDirection direction})` — now a thin wrapper: delegates to `computeSeries` with `windowMonths: 1` and returns its single point's report (`MonthlyCategoryReport.empty` if the series comes back empty).

`Future<List<MonthlyReportPoint>> computeSeries({required DateTime anchorMonth, required int? windowMonths, String? accountUuid, required ReportDirection direction})` — the months `[anchor − (windowMonths − 1) … anchor]`, oldest first.

The load itself sits in a private `_load`, shared with `computeSpan`: bookings, positions and the category tree for the whole span, plus the bookings bucketed per month. It answers `null` when nothing is in scope, which only an open window can report — a fixed one always has its months, empty or not. Everything in the list below is `_load`'s behaviour and therefore identical for both callers.

- **Transfers excluded before rollup** — a transfer (booking with `kind == transfer`) is filtered out before anything else, so it appears in neither `Ausgaben` nor `Einnahmen`, and an uncategorized transfer does not land in the uncategorized row either. **Forecast inherits this exclusion** because it reads the same rollup.
- Bookings, positions and the category tree each load **once** for the whole span; the per-month loop only re-aggregates.
- Bookings come from `TransactionRepository.findByAccount`; with `accountUuid == null` it loops `AccountRepository.findAll()` (non-archived only, so an archived account drops out).
- `windowMonths == null` starts the series at the first month with anything in scope, and returns `[]` when there is none. Otherwise the window is exactly `windowMonths` long regardless of data.
- A month with no bookings still gets a point, carrying `MonthlyCategoryReport.empty` — the forecast needs a contiguous series, and a gap is a real zero.
- Direction is decided on the **booking's** sign, not per position, so an opposing Restposten stays with its booking.
- Counting unit: a position when the booking has any active ones, otherwise the booking itself.
- A position's category always comes from `effectiveCategoryUuid` (drilldown resolver), never from `LineItem.categoryUuid` directly.
- Positions load in one query via `LineItemRepository.findByTransactions`.
- Categories load with `includeArchived: true`, so an archived category still carries its amounts.
- A `categoryUuid` pointing at a category that no longer exists counts as uncategorized rather than vanishing.
- Sums stay signed internally and become magnitudes only at the row edge (`abs()`), so a subtree can net against itself.
- Rollup walks `buildCategoryTree`; a parent netting to zero keeps its row while a descendant has one, or that descendant would have no level to sit on.
- The report trusts the Restposten invariant from ticket 019: positions add up to their booking, so replacing a booking by its positions loses nothing.

`Future<ResultSeries> computeResultSeries({required DateTime anchorMonth, required int windowMonths, String? accountUuid})` — one `MonthResult` per month of the span.

- Runs `computeSeries` **once per direction** and zips the two by index; the figures are the very `totalCents` the table below them shows, so a result cannot contradict its own rows. Both windows are non-null, so the two series cover the same months in the same order.
- Deliberately no second aggregation and no shared load: the price is one extra pass over bookings, positions and tree per recomputation, accepted for a local database with one user (ticket 052). `findByAccount` has no date bound anyway, so a per-month query is the cheaper lever if this ever matters (noted in 059).
- Transfers, the counting unit and the direction rule are whatever `computeSeries` already does — this method adds arithmetic, not policy.

`Future<MonthlyCategoryReport> computeSpan({required DateTime fromMonth, required DateTime toMonth, String? accountUuid, required ReportDirection direction})` — the whole span rolled up **once**, as a single report rather than twelve folded ones. Maps the span onto the anchor/window language and hands `_load`'s whole `inScope` list to the same `_reportFrom` the monthly loop uses, so the rollup arithmetic stays in one place.

`Future<YearCategoryReport> computeCategoryResult({required DateTime fromMonth, required DateTime toMonth, String? accountUuid})` — `computeSpan` once per direction, unioned by category and netted (ADR 0156).

- A category listed in only one direction gets `0` on the other side; the union keeps one row per `categoryUuid`.
- The uncategorized remainder becomes one netted row with `categoryUuid == null`, appended before the sort so it takes its place by magnitude.
- Sorted by `netCents.abs()` DESC, so the biggest earner and the biggest cost end up as neighbours.

## Forecast — `domain/forecast.dart`
`minimumForecastMonths = 3` — fewer filled months than this and a line is not fit.

**`MonthValue`** — one month, magnitude only: `year`, `month`, `cents`, getter `monthStart`.

**`LinearFit`** — `slope` (cents/month), `intercept` (value at `x = 0`), `r2`, `valueAt(int x)`. `fitLinear(List<int> values)` is ordinary least squares over `x = 0 … n−1`; `r2` is `0` for a series with no variance (a flat series is not a perfect fit, and `0/0` must not surface as `NaN`).

**`ForecastResult`** — `history`, `forecast` (both `List<MonthValue>`), `slopeCentsPerMonth`, `interceptCents` (fitted value at the first history month), `r2`. `.insufficient(history)` sets an empty `forecast` and zeroed slope/intercept/r2; `.empty` is `.insufficient(<MonthValue>[])`. `hasForecast` = `forecast.isNotEmpty`. `fittedCentsAt(int x)` = the fitted line at month index `x` counted from the first history month.

**`ForecastFilter`** — value-equal (provider family key). Ctor + `.of(DateTime anchor, {categoryUuid, ...})`.

| Field | Type | Notes |
|-------|------|-------|
| `categoryUuid` | String | |
| `anchorYear` / `anchorMonth` | int | getter `anchor` |
| `accountUuid` | String? | `null` = all non-archived accounts |
| `direction` | `ReportDirection` | default `expenses` |
| `windowMonths` | int? | default `12`; `null` = all history |
| `horizonMonths` | int | default `6` |

Copy helpers: `withCategory`, `withAccount`, `withDirection`, `withWindow`, `withHorizon`.

## Forecast service — `domain/forecast_service.dart`
`ForecastService(monthlyCategoryReportService)`, one method:
`Future<ForecastResult> compute({required String categoryUuid, required DateTime anchorMonth, required int? windowMonths, required int horizonMonths, String? accountUuid, required ReportDirection direction})`.

- Calls `computeSeries` for the history, then reads each point's value as `rowFor(categoryUuid)?.rollupCents ?? 0` — same rollup the report shows, so forecast and report can never disagree about what a month was worth.
- History shorter than `minimumForecastMonths` → `ForecastResult.insufficient(history)`.
- Otherwise `fitLinear` over the history's cents, then one `MonthValue` per horizon month, each floored at `0` (a falling trend runs through zero eventually; negative spending is not a thing).

## Providers — `domain/analytics_providers.dart`
- `monthlyCategoryReportServiceProvider`, `forecastServiceProvider` (built on top of it).
- `monthlyCategoryReportProvider` — `StreamProvider.family<MonthlyCategoryReport, MonthlyReportFilter>`.
- `resultSeriesProvider` — `StreamProvider.family<ResultSeries, ResultFilter>`, one month or one calendar year. Separate from the report provider because its key must not carry a direction.
- `yearCategoryReportProvider` — `StreamProvider.family<YearCategoryReport, ResultFilter>`, the netted category breakdown of `filter.year`. Shares the key type with `resultSeriesProvider` for the same reason: a netted figure covers both directions.
- `forecastProvider` — `StreamProvider.family<ForecastResult, ForecastFilter>`.
- Both emit an initial snapshot, then recompute on the shared private `_dataChanges(isar)` — a `StreamGroup.merge` of `watchLazy()` over `transactions`, `lineItems`, `categorys`, `accounts`. Mirrors `LocalBalanceService`.

The file imports the four entity libraries because the Isar collection getters are extensions from their `.g.dart` parts.

## UI (`presentation/`)
**`MonthlyCategoryReportScreen`** — owns the filter state (`MonthlyReportFilter` + a private `_ReportMode` + a private `_YearBreakdown`). Period row (prev/next arrows + tap → `showDatePicker` opened in year mode), account chip (`Alle Konten` default), `SegmentedButton` Monat/Jahr, and one slot that holds `SegmentedButton` Ausgaben/Einnahmen in month mode and Monate/Kategorien in year mode. Empty state: `Keine Transaktionen für <Monat>`, resp. the bare year under `Kategorien` — `_EmptyState` takes the span label, it does not format one.

- **Month mode** (`_MonthBody`) — `ResultSummaryLine` above the donut, then the existing donut + table. The line renders for an empty month too (zeros): "nothing happened" and "balanced" are both 0, and the table keeps its own empty state. It reads `valueOrNull`, so a failure is reported once, by the report area below it.
- **Year mode, `Monate`** (`_YearBody`) — `YearResultView` instead of donut and table; the period row steps ±12 months and shows a plain year label, and the **direction filter is hidden**: the year nets both directions instead of switching between them. Error text here is `Ergebnis nicht berechenbar: …` — nothing else on the surface would carry it.
- **Year mode, `Kategorien`** (`_YearCategoryBody`) — `YearCategoryView` over `yearCategoryReportProvider`, with the header figures taken from the series `Monate` already shows, so the two cuts cannot disagree on them. While that series is still loading it shows the spinner rather than the empty state, which would otherwise flash for a year that does have data. Error text is `Report nicht berechenbar: …`, as in month mode.
- The mode never touches `MonthlyReportFilter`, so the month survives a trip through year mode; year arrows are `shiftMonths(±12)`. The breakdown choice outlives that trip too — `Jahr → Monat → Jahr` returns to the cut it left.

**`result_view.dart`** — `ResultSummaryLine({series, leadingLabel})`: `Einnahmen · Ausgaben · Ergebnis` as three right-aligned columns, label above amount. The result carries **its sign** (`formatCentsEurSigned`) plus `netResultColor` — `colorScheme.error` below zero, `Colors.green.shade700` above, default at zero, the same pair the booking list uses. `leadingLabel` adds a first column, which is what lets the line double as the header row of the year table.

**`YearResultView({year, series, onMonthTap})`** — the summary line with the year as `leadingLabel`, then one row per month: German month name plus the same three columns, muted income/expenses and an emphasised net. Shared `_labelFlex` / `_figureFlex` keep header and rows aligned; every cell is `maxLines: 1` with ellipsis. A row taps back into month mode for that month (no chevron — the column widths carry no fourth trailing widget).

**`YearCategoryView({year, series, report, onCategoryTap})`** — the year's summary line as the header, then one row per root category: name plus `Einnahmen`, `Ausgaben` and a signed `Ergebnis`. Lives in `result_view.dart` so it inherits the shared `_labelFlex` / `_figureFlex`, the `maxLines: 1` ellipsis and `netResultColor` rather than re-deciding them. A category with children renders its name at `fontWeight: w600` and is tappable; one without renders normally and `onTap` is `null`, so a childless row swallows no tap. The emphasis **is** the whole affordance — a chevron would shrink the label column, which is already the tight case at 360 px. `Ohne Kategorie` renders muted and is never tappable.

**`YearCategorySubtreeView({year, parent, report})`** — the tapped category's children, same three columns. The header is a `ResultSummaryLine` over a one-point series built from the parent's **rollup** figures, so the subtree's `Ergebnis` equals the tapped row's by construction; the parent's **own** amounts render as a non-tappable first row `<Name> (direkt)`. Since ticket 051 capped the tree at two levels, every row here is a leaf — none is emphasised and none is tappable.

**`YearCategorySubtreeScreen({filter, categoryUuid})`** — carries the `ResultFilter` it was pushed with, so both levels describe the same year. App-bar title `<Jahr> · <Name>`. No `Monate` / `Kategorien` choice of its own: it follows whatever pushed it.

**`ReportLevelView`** — donut + table for one level, reused by both screens. Uncategorized renders as a muted first row labelled `Ohne Kategorie` and is **excluded** from the donut. Slice labels below 8 % are dropped (text would not fit the arc). A row is tappable only when the category has children.

**`CategorySubtreeReportScreen`** — children of one category. Carries the filter it was pushed with (fixed, shown as `<Monat> · Ausgaben` under the app-bar title) so both levels always describe the same month. The parent's own amounts render as a non-tappable first row `<Name> (direkt)` with its own slice, which makes the drilldown total equal the `rollupCents` of the row that was tapped.

**`account_filter_sheet.dart`** — `pickAccount(context, {selected}) → Future<AccountPick?>`; `AccountPick(null)` means all accounts, a `null` return means dismissed (same load-bearing distinction as `CategoryPick`).

Amounts render through `formatCentsEur`; month labels through `formatMonthYearDe` (`lib/core/format/date_format.dart`), which spells German month names out rather than pulling intl locale data.

**`ForecastScreen({initialFilter})`** — no filter → `Kategorie wählen, um eine Prognose zu sehen`. With one, an `fl_chart` `LineChart` carrying three bars, in order:

| Bar | Style | Content |
|-----|-------|---------|
| Fitted line | thin, no dots | `fittedCentsAt(0)` → `fittedCentsAt(lastHistoryIndex)` |
| History | dots | one spot per history month |
| Projection | dashed | repeats the last history spot first, so it connects, then one spot per forecast month |

Below the chart: `Trend +12,34 € pro Monat` (`slopeCentsPerMonth`) with subtitle `Anpassungsgüte NN %` (`r2 * 100`, rounded); one row per projected month labelled `MM/YYYY`.

Controls: category chip (`CategoryChip`, tap → `pickCategory`), account chip (`pickAccount`), direction `SegmentedButton`, `Fenster` (3/6/12/Alle) and `Horizont` (3/6/12) `ChoiceChip` rows. Every control except the category picker is disabled until a category is chosen. Empty state when `hasForecast` is false: `Zu wenige Daten für Prognose (mindestens 3 Monate)`.

**Entry points**
- `Mehr` tab → `Prognose` tile (`MenuScreen`, see infrastructure.md) — pushed without a filter, so the anchor is the current month and the category is picked in the screen.
- Deep link from the report — **long-press** a category row in `ReportLevelView`, or the `Prognose` app-bar action in `CategorySubtreeReportScreen`. Both call `ReportLevelView.openForecast(context, reportFilter:, categoryUuid:)`, which copies category, account, direction and the report's month into a `ForecastFilter`.
- The `(direkt)` pseudo row and the `Ohne Kategorie` row have no long-press — neither stands for a category.

**Behaviour**
- The value per month is that category's `rollupCents` (own + descendants) — identical to the report.
- A projection below zero is floored at `0`.
- `r2` is `0` for a series with no variance (a flat series is not a perfect fit, and `0/0` must not surface as `NaN`).

## Item price trends — `domain/item_price_trend.dart`
**`PricePoint`** — `date` (the parent booking's `bookingDate`), `unitPriceCents` (magnitude).

**`ItemGroup`** — `normalizedKey`, `label`, `purchaseCount`, `latestUnitPriceCents`, `latestDate`. `label` = spelling of most recent purchase, trimmed; one spelling per casing/whitespace variant, newest is best guess at current usage.

**`ItemPriceSeries`** — `normalizedKey`, `label`, `points` (oldest first). Getters: `isEmpty`, `count`, `minUnitPriceCents`, `maxUnitPriceCents` (both `null` when empty). Named ctor `.emptyFor(key)`.

## Item price trend service — `domain/item_price_trend_service.dart`
`ItemPriceTrendService(transactionRepo, lineItemRepo, accountRepo)`, two methods:
- `Future<List<ItemGroup>> searchGroups(String query)` — query normalized; blank → `[]`; substring match on normalized key; sorted `purchaseCount` DESC, ties by `label` ASC.
- `Future<ItemPriceSeries> series(String normalizedKey)` — normalizes argument, `.emptyFor(key)` for unknown key.

**Grouping & pricing**
- Grouping key = `normalizeForMatching` (`lib/core/text/normalize.dart`) — same as dedupe/tagging. Different sorts stay separate (`h-milch 1,5 %` vs `h-milch 3,5 %`); OCR spelling variants also separate, no fuzzy merge.
- Unit price per purchase, priority: printed `unitPriceCents` → `round(abs(amountCents) / quantity)` when quantity set → `abs(amountCents)`.
- `kind == restposten` excluded — managed row is a booking diff, not an article.
- Only positions count, never booking totals.
- Bookings per account via `AccountRepository.findAll()` + `TransactionRepository.findByAccount`, one `findByTransactions` bulk query — same repo boundary as monthly report. Archived accounts, soft-deleted bookings and positions drop out.

## Item price trend providers — `domain/analytics_providers.dart`
- `itemPriceTrendServiceProvider`.
- `itemGroupSearchProvider` — `StreamProvider.autoDispose.family<List<ItemGroup>, String>`, key = raw query.
- `itemPriceSeriesProvider` — `StreamProvider.autoDispose.family<ItemPriceSeries, String>`, key = normalized key.
- Both emit initial snapshot, recompute on `_dataChanges(isar)`, same as report and forecast. `autoDispose` because family key is user text.

## Item price chart UI (`presentation/`)
**`ItemPriceTrendScreen`** — app-bar `Preistrends`, `TextField` (`Artikel suchen`) debounced 300 ms. Blank → `Artikel suchen, um seinen Preisverlauf zu sehen`. No hits → `Keine Artikel gefunden`. Row shows label, purchase count (singular/plural), latest unit price, chevron; tap pushes chart.

**`ItemPriceChartScreen({normalizedKey, title})`** — raw spelling as `title` (normalized key is lookup only). `0` points → `Keine Käufe erfasst`; exactly `1` → `Nur ein Datenpunkt (X,XX €) — kein Trend darstellbar`; else `fl_chart` `LineChart` with one bar, one dot per purchase. X = days since first purchase (real time axis, 8-week gap reads as one), collapsed to `1` when one day. Y padded around min/max, **no zero anchor**. Min/max are `extraLinesData` horizontal dashed, labelled `Max <price>` / `Min <price>`, collapsing to single `Preis <price>` line when all equal; extreme dots drawn larger. Below chart: `<n> Käufe erfasst` + `Zuletzt <price> am <dd.MM.yyyy>`.

- Amounts render through `formatCentsEur`, dates through `formatDateDe`.

**Entry points**
- `Mehr` tab → `Preistrends` tile (`MenuScreen`).
- Long-press on position row in `LineItemsSection` (Drilldown) pushes that row's history directly, normalizing description as key. Restposten row has no long-press.
