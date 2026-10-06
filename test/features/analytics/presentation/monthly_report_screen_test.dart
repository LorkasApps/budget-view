import 'package:budget_view/core/format/date_format.dart';
import 'package:budget_view/core/money/money.dart';
import 'package:budget_view/features/account/data/account.dart';
import 'package:budget_view/features/account/data/account_type.dart';
import 'package:budget_view/features/account/domain/account_providers.dart';
import 'package:budget_view/features/analytics/domain/analytics_providers.dart';
import 'package:budget_view/features/analytics/domain/monthly_category_report.dart';
import 'package:budget_view/features/analytics/domain/forecast.dart';
import 'package:budget_view/features/analytics/domain/result_series.dart';
import 'package:budget_view/features/analytics/domain/year_category_report.dart';
import 'package:budget_view/features/analytics/presentation/forecast_screen.dart';
import 'package:budget_view/features/analytics/presentation/monthly_category_report_screen.dart';
import 'package:budget_view/features/analytics/presentation/result_view.dart';
import 'package:budget_view/features/category/data/category.dart';
import 'package:budget_view/features/category/domain/category_providers.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _foodUuid = 'cat-food';
const _drinksUuid = 'cat-drinks';
const _rentUuid = 'cat-rent';

CategoryRow _row({
  required String uuid,
  required String name,
  required int ownCents,
  required int rollupCents,
  int depth = 0,
  String? parentCategoryUuid,
}) => CategoryRow(
  categoryUuid: uuid,
  name: name,
  iconName: 'label',
  colorHex: '#607D8B',
  ownCents: ownCents,
  rollupCents: rollupCents,
  depth: depth,
  parentCategoryUuid: parentCategoryUuid,
);

final _expenses = MonthlyCategoryReport(
  rows: [
    _row(
      uuid: _foodUuid,
      name: 'Lebensmittel',
      ownCents: 1000,
      rollupCents: 1250,
    ),
    _row(uuid: _rentUuid, name: 'Miete', ownCents: 900, rollupCents: 900),
    _row(
      uuid: _drinksUuid,
      name: 'Getränke',
      ownCents: 250,
      rollupCents: 250,
      depth: 1,
      parentCategoryUuid: _foodUuid,
    ),
  ],
  uncategorizedCents: 300,
  totalCents: 2450,
);

// The uncategorized share keeps `Gesamt` distinct from the single row's amount,
// so an assertion on either one stays unambiguous.
final _income = MonthlyCategoryReport(
  rows: [
    _row(
      uuid: 'cat-salary',
      name: 'Gehalt',
      ownCents: 250000,
      rollupCents: 250000,
    ),
  ],
  uncategorizedCents: 500,
  totalCents: 250500,
);

final _giroOnly = MonthlyCategoryReport(
  rows: [_row(uuid: _rentUuid, name: 'Miete', ownCents: 900, rollupCents: 900)],
  uncategorizedCents: 100,
  totalCents: 1000,
);

final _account = Account()
  ..uuid = 'acc-1'
  ..name = 'Girokonto'
  ..type = AccountType.giro
  ..openingBalanceCents = 0
  ..openingDate = DateTime(2026, 1, 1);

final _now = DateTime.now();
final _previous = DateTime(_now.year, _now.month - 1);

/// The fake stands in for the service: it answers per filter, so a tap on a
/// filter control is observable as a different report.
MonthlyCategoryReport _reportFor(MonthlyReportFilter filter) {
  if (filter.year != _now.year || filter.month != _now.month) {
    return MonthlyCategoryReport.empty;
  }
  if (filter.direction == ReportDirection.income) return _income;
  if (filter.accountUuid != null) return _giroOnly;
  return _expenses;
}

MonthResult _point(int month, {int income = 0, int expenses = 0, int? year}) =>
    MonthResult(
      year: year ?? _now.year,
      month: month,
      incomeCents: income,
      expenseCents: expenses,
    );

/// Deliberately different figures from the report fake above: the result line
/// is fed by its own provider, so no assertion here can pass by accidentally
/// matching an amount from the table.
ResultSeries _resultFor(ResultFilter filter) {
  if (filter.isYear) {
    if (filter.year != _now.year) {
      return ResultSeries([
        for (var m = 1; m <= 12; m++) _point(m, year: filter.year),
      ]);
    }
    return ResultSeries([
      _point(1, income: 100000, expenses: 40000),
      _point(2),
      _point(3, expenses: 70000),
      for (var m = 4; m <= 12; m++) _point(m),
    ]);
  }
  if (filter.year == _now.year && filter.month == _now.month) {
    return ResultSeries([
      if (filter.accountUuid != null)
        _point(_now.month, income: 111100, expenses: 22200)
      else
        _point(_now.month, income: 300000, expenses: 187682),
    ]);
  }
  if (filter.year == _previous.year && filter.month == _previous.month) {
    return ResultSeries([
      _point(
        _previous.month,
        income: 50000,
        expenses: 59307,
        year: _previous.year,
      ),
    ]);
  }
  return ResultSeries([_point(filter.month!, year: filter.year)]);
}

CategoryResultRow _netRow({
  required String? uuid,
  required String? name,
  String? parentCategoryUuid,
  int ownIncome = 0,
  int ownExpense = 0,
  int rollupIncome = 0,
  int rollupExpense = 0,
}) => CategoryResultRow(
  categoryUuid: uuid,
  name: name,
  parentCategoryUuid: parentCategoryUuid,
  ownIncomeCents: ownIncome,
  ownExpenseCents: ownExpense,
  rollupIncomeCents: rollupIncome,
  rollupExpenseCents: rollupExpense,
);

/// Already in the order the service hands over — by magnitude of the result,
/// so `Gehalt` (+3.600) leads and `Ohne Kategorie` (−40) trails. `Getränke`
/// sits under `Lebensmittel` and must not surface at top level.
final _yearCategories = YearCategoryReport([
  _netRow(
    uuid: 'cat-salary',
    name: 'Gehalt',
    ownIncome: 360000,
    rollupIncome: 360000,
  ),
  _netRow(
    uuid: _rentUuid,
    name: 'Miete',
    ownExpense: 120000,
    rollupExpense: 120000,
  ),
  _netRow(
    uuid: _foodUuid,
    name: 'Lebensmittel',
    ownExpense: 10000,
    rollupIncome: 5000,
    rollupExpense: 90000,
  ),
  _netRow(
    uuid: _drinksUuid,
    name: 'Getränke',
    parentCategoryUuid: _foodUuid,
    ownIncome: 5000,
    ownExpense: 80000,
    rollupIncome: 5000,
    rollupExpense: 80000,
  ),
  _netRow(
    uuid: null,
    name: null,
    ownIncome: 500,
    ownExpense: 4500,
    rollupIncome: 500,
    rollupExpense: 4500,
  ),
]);

YearCategoryReport _yearCategoryFor(ResultFilter filter) =>
    filter.year == _now.year ? _yearCategories : YearCategoryReport.empty;

/// Only the summary line, so `Ausgaben` and `Einnahmen` cannot be confused with
/// the direction filter's segments, which carry the same two words.
Finder _inResultLine(Finder matching) =>
    find.descendant(of: find.byType(ResultSummaryLine), matching: matching);

/// The pushed route does not remove the year table from the tree, and an
/// amount can repeat across the two levels — so a drilldown assertion has to
/// say which level it means.
Finder _inSubtree(Finder matching) => find.descendant(
  of: find.byType(YearCategorySubtreeView),
  matching: matching,
);

FontWeight? _labelWeight(WidgetTester tester, String label) =>
    tester.widget<Text>(find.text(label)).style?.fontWeight;

double _rowTop(WidgetTester tester, String label) =>
    tester.getTopLeft(find.text(label)).dy;

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountsProvider(false).overrideWith((ref) => Stream.value([_account])),
          monthlyCategoryReportProvider.overrideWith(
            (ref, filter) => Stream.value(_reportFor(filter)),
          ),
          resultSeriesProvider.overrideWith(
            (ref, filter) => Stream.value(_resultFor(filter)),
          ),
          yearCategoryReportProvider.overrideWith(
            (ref, filter) => Stream.value(_yearCategoryFor(filter)),
          ),
          // Reached by long-pressing a row; the forecast itself is covered in
          // forecast_screen_test.dart, here only the hand-over matters.
          categoriesProvider(true).overrideWith(
            (ref) => Stream.value([
              Category()
                ..uuid = _foodUuid
                ..name = 'Lebensmittel',
            ]),
          ),
          forecastProvider.overrideWith(
            (ref, filter) => Stream.value(ForecastResult.empty),
          ),
        ],
        child: const MaterialApp(home: MonthlyCategoryReportScreen()),
      ),
    );
    await settle(tester);
  }

  testWidgets('renders donut, total and one row per category', (tester) async {
    await pumpScreen(tester);

    expect(find.byType(PieChart), findsOneWidget);
    expect(find.text('Gesamt'), findsOneWidget);
    // Compared through the formatter: it puts a non-breaking space before €.
    expect(find.text(formatCentsEur(2450)), findsOneWidget);
    expect(find.text('Lebensmittel'), findsOneWidget);
    expect(find.text('Miete'), findsOneWidget);
    // Getränke sits one level down and only shows after a drilldown.
    expect(find.text('Getränke'), findsNothing);
  });

  testWidgets('uncategorized shows as its own row, outside the donut', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(find.text('Ohne Kategorie'), findsOneWidget);
    expect(find.text(formatCentsEur(300)), findsOneWidget);
    expect(find.text('nicht im Diagramm'), findsOneWidget);
    final chart = tester.widget<PieChart>(find.byType(PieChart));
    expect(chart.data.sections, hasLength(2));
  });

  testWidgets('the month arrows move the report and hit the empty state', (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(
      find.text(formatMonthYearDe(_now.year, _now.month)),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Nächster Monat'));
    await settle(tester);

    final next = DateTime(_now.year, _now.month + 1);
    expect(find.text(formatMonthYearDe(next.year, next.month)), findsOneWidget);
    expect(
      find.text('Keine Transaktionen für ${formatMonthYearDe(next.year, next.month)}'),
      findsOneWidget,
    );
  });

  testWidgets('the direction toggle switches to income', (tester) async {
    await pumpScreen(tester);

    // Scoped to the segment: `Einnahmen` is also a label of the result line.
    await tester.tap(
      find.descendant(
        of: find.byType(SegmentedButton<ReportDirection>),
        matching: find.text('Einnahmen'),
      ),
    );
    await settle(tester);

    expect(find.text('Gehalt'), findsOneWidget);
    expect(find.text('Miete'), findsNothing);
    expect(find.text(formatCentsEur(250000)), findsOneWidget);
  });

  testWidgets('the account chip filters to one account', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Alle Konten'));
    await settle(tester);
    await tester.tap(find.text('Girokonto').last);
    await settle(tester);

    expect(find.text('Girokonto'), findsOneWidget);
    expect(find.text('Lebensmittel'), findsNothing);
    expect(find.text(formatCentsEur(900)), findsOneWidget);
  });

  testWidgets('tapping a parent drills into its children plus "(direkt)"', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Lebensmittel'));
    await settle(tester);

    expect(find.text('Lebensmittel (direkt)'), findsOneWidget);
    expect(find.text('Getränke'), findsOneWidget);
    // Total of the drilldown equals the row that was tapped. Scoped to the
    // pushed route — the root screen stays mounted underneath and shows the
    // same amount on its Lebensmittel row.
    expect(
      find.descendant(
        of: find.byType(CategorySubtreeReportScreen),
        matching: find.text(formatCentsEur(1250)),
      ),
      findsOneWidget,
    );
    // Own 10,00 € and the child's 2,50 € are the two slices here.
    final chart = tester.widget<PieChart>(
      find.descendant(
        of: find.byType(CategorySubtreeReportScreen),
        matching: find.byType(PieChart),
      ),
    );
    expect(chart.data.sections, hasLength(2));
  });

  testWidgets('long-pressing a row hands the filter to the forecast', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.longPress(find.text('Lebensmittel'));
    await settle(tester);

    final screen = tester.widget<ForecastScreen>(find.byType(ForecastScreen));
    final handed = screen.initialFilter!;
    expect(handed.categoryUuid, _foodUuid);
    expect(handed.anchorYear, _now.year);
    expect(handed.anchorMonth, _now.month);
    expect(handed.direction, ReportDirection.expenses);
    expect(handed.accountUuid, isNull);
  });

  testWidgets('the uncategorized row has no forecast to offer', (tester) async {
    await pumpScreen(tester);

    await tester.longPress(find.text('Ohne Kategorie'));
    await settle(tester);

    expect(find.byType(ForecastScreen), findsNothing);
  });

  testWidgets('a leaf category offers no drilldown', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Miete'));
    await settle(tester);

    expect(find.text('Miete (direkt)'), findsNothing);
  });

  testWidgets('the month carries a result line above the donut', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(_inResultLine(find.text('Einnahmen')), findsOneWidget);
    expect(_inResultLine(find.text('Ausgaben')), findsOneWidget);
    expect(_inResultLine(find.text('Ergebnis')), findsOneWidget);
    expect(_inResultLine(find.text(formatCentsEur(300000))), findsOneWidget);
    expect(_inResultLine(find.text(formatCentsEur(187682))), findsOneWidget);
    // The one figure on this screen that shows its sign.
    expect(
      _inResultLine(find.text('+${formatCentsEur(112318)}')),
      findsOneWidget,
    );
  });

  testWidgets('a month in the minus shows a negative result', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('Vorheriger Monat'));
    await settle(tester);

    expect(_inResultLine(find.text(formatCentsEur(-9307))), findsOneWidget);
  });

  testWidgets('an empty month still shows zeros, not an empty line', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('Nächster Monat'));
    await settle(tester);

    expect(find.byType(ResultSummaryLine), findsOneWidget);
    expect(_inResultLine(find.text(formatCentsEur(0))), findsNWidgets(3));
  });

  testWidgets('the direction filter never reaches the result figures', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(SegmentedButton<ReportDirection>),
        matching: find.text('Einnahmen'),
      ),
    );
    await settle(tester);

    expect(_inResultLine(find.text(formatCentsEur(300000))), findsOneWidget);
    expect(_inResultLine(find.text(formatCentsEur(187682))), findsOneWidget);
  });

  testWidgets('the account chip reaches the result figures', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Alle Konten'));
    await settle(tester);
    await tester.tap(find.text('Girokonto').last);
    await settle(tester);

    expect(_inResultLine(find.text(formatCentsEur(111100))), findsOneWidget);
    expect(
      _inResultLine(find.text('+${formatCentsEur(88900)}')),
      findsOneWidget,
    );
  });

  testWidgets('the year mode lists twelve months instead of the table', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Jahr'));
    await settle(tester);

    expect(find.text('Januar'), findsOneWidget);
    expect(find.text('Dezember'), findsOneWidget);
    expect(find.byType(YearResultView), findsOneWidget);
    // No category table and no donut to filter by direction.
    expect(find.byType(PieChart), findsNothing);
    expect(find.text('Gesamt'), findsNothing);
    expect(find.byType(SegmentedButton<ReportDirection>), findsNothing);
    // Januar brings 1.000,00 €, März costs 700,00 €: the year nets −100,00 €.
    expect(_inResultLine(find.text(formatCentsEur(100000))), findsOneWidget);
    expect(_inResultLine(find.text(formatCentsEur(110000))), findsOneWidget);
    expect(_inResultLine(find.text(formatCentsEur(-10000))), findsOneWidget);
  });

  testWidgets('the year steps with arrows and keeps the account filter', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Jahr'));
    await settle(tester);

    await tester.tap(find.byTooltip('Nächstes Jahr'));
    await settle(tester);

    expect(
      _inResultLine(find.text('${_now.year + 1}')),
      findsOneWidget,
    );
    expect(find.byTooltip('Nächster Monat'), findsNothing);
    expect(find.text('Alle Konten'), findsOneWidget);
  });

  testWidgets('tapping a month row returns to that month', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Jahr'));
    await settle(tester);

    await tester.tap(find.text('März'));
    await settle(tester);

    expect(find.text(formatMonthYearDe(_now.year, 3)), findsOneWidget);
    expect(find.byType(YearResultView), findsNothing);
    expect(find.byType(SegmentedButton<ReportDirection>), findsOneWidget);
  });

  Future<void> openCategories(WidgetTester tester) async {
    await tester.tap(find.text('Jahr'));
    await settle(tester);
    await tester.tap(find.text('Kategorien'));
    await settle(tester);
  }

  testWidgets('the breakdown switch belongs to year mode only', (tester) async {
    await pumpScreen(tester);

    expect(find.byType(SegmentedButton<ReportDirection>), findsOneWidget);
    expect(find.text('Monate'), findsNothing);
    expect(find.text('Kategorien'), findsNothing);

    await tester.tap(find.text('Jahr'));
    await settle(tester);

    expect(find.text('Monate'), findsOneWidget);
    expect(find.text('Kategorien'), findsOneWidget);
    expect(find.byType(SegmentedButton<ReportDirection>), findsNothing);
  });

  testWidgets('Kategorien keys the same columns by category', (tester) async {
    await pumpScreen(tester);
    await openCategories(tester);

    expect(find.byType(YearCategoryView), findsOneWidget);
    expect(find.byType(YearResultView), findsNothing);
    expect(find.text('Januar'), findsNothing);
    expect(find.text('Gehalt'), findsOneWidget);
    expect(find.text('Miete'), findsOneWidget);
    expect(find.text('Lebensmittel'), findsOneWidget);
    expect(find.text('Ohne Kategorie'), findsOneWidget);
    // A child belongs to its subtree, not to the root list.
    expect(find.text('Getränke'), findsNothing);
    // 900,00 € spent against a 50,00 € refund — the netted figure neither
    // direction's tree can show on its own.
    expect(find.text(formatCentsEurSigned(-85000)), findsOneWidget);
    expect(find.text(formatCentsEurSigned(360000)), findsOneWidget);
    // No donut: a netted row can be negative and a slice cannot be.
    expect(find.byType(PieChart), findsNothing);
  });

  testWidgets('rows sort by magnitude, Ohne Kategorie among them', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openCategories(tester);

    expect(_rowTop(tester, 'Gehalt'), lessThan(_rowTop(tester, 'Miete')));
    expect(_rowTop(tester, 'Miete'), lessThan(_rowTop(tester, 'Lebensmittel')));
    expect(
      _rowTop(tester, 'Lebensmittel'),
      lessThan(_rowTop(tester, 'Ohne Kategorie')),
    );
  });

  testWidgets('a category with children is heavier and drills down', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openCategories(tester);

    expect(_labelWeight(tester, 'Lebensmittel'), FontWeight.w600);
    expect(_labelWeight(tester, 'Miete'), isNot(FontWeight.w600));

    await tester.tap(find.text('Lebensmittel'));
    await settle(tester);

    expect(find.byType(YearCategorySubtreeView), findsOneWidget);
    expect(find.text('${_now.year} · Lebensmittel'), findsOneWidget);
    expect(_inSubtree(find.text('Lebensmittel (direkt)')), findsOneWidget);
    expect(_inSubtree(find.text('Getränke')), findsOneWidget);
    // 100,00 € directly plus 750,00 € below adds up to the 850,00 € the
    // tapped row showed.
    expect(_inSubtree(find.text(formatCentsEurSigned(-10000))), findsOneWidget);
    expect(_inSubtree(find.text(formatCentsEurSigned(-75000))), findsOneWidget);
    expect(
      _inResultLine(find.text(formatCentsEurSigned(-85000))),
      findsOneWidget,
    );
  });

  testWidgets('a leaf category swallows no tap', (tester) async {
    await pumpScreen(tester);
    await openCategories(tester);

    await tester.tap(find.text('Miete'));
    await settle(tester);

    expect(find.byType(YearCategorySubtreeView), findsNothing);
    expect(find.byType(YearCategoryView), findsOneWidget);
  });

  testWidgets('the breakdown survives a trip through month mode', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openCategories(tester);
    expect(_inResultLine(find.text('${_now.year}')), findsOneWidget);

    await tester.tap(find.text('Monat'));
    await settle(tester);
    expect(find.byType(YearCategoryView), findsNothing);

    await tester.tap(find.text('Jahr'));
    await settle(tester);

    expect(find.byType(YearCategoryView), findsOneWidget);
    expect(find.byType(YearResultView), findsNothing);
    expect(_inResultLine(find.text('${_now.year}')), findsOneWidget);
  });

  testWidgets('an empty year is zeros under Monate, empty under Kategorien', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Jahr'));
    await settle(tester);
    await tester.tap(find.byTooltip('Nächstes Jahr'));
    await settle(tester);

    expect(find.byType(YearResultView), findsOneWidget);
    expect(find.text('Januar'), findsOneWidget);
    expect(_inResultLine(find.text(formatCentsEur(0))), findsWidgets);

    await tester.tap(find.text('Kategorien'));
    await settle(tester);

    expect(find.byType(YearCategoryView), findsNothing);
    expect(
      find.text('Keine Transaktionen für ${_now.year + 1}'),
      findsOneWidget,
    );
  });
}
