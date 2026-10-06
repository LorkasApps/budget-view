import '../../account/domain/account_repository.dart';
import '../../category/data/category.dart';
import '../../category/domain/category_repository.dart';
import '../../category/domain/category_tree.dart';
import '../../drilldown/data/line_item.dart';
import '../../drilldown/domain/category_resolver.dart';
import '../../drilldown/domain/line_item_repository.dart';
import '../../transaction/data/transaction.dart';
import '../../transaction/domain/transaction_repository.dart';
import 'monthly_category_report.dart';
import 'result_series.dart';
import 'year_category_report.dart';

/// Aggregates bookings into the category tree, one month at a time.
///
/// The smallest unit is a position when the booking has any, otherwise the
/// booking itself — and a position's category always comes from
/// [effectiveCategoryUuid], never from `LineItem.categoryUuid` directly, so the
/// fractal rule cannot drift between call sites (see drilldown.md).
class MonthlyCategoryReportService {
  MonthlyCategoryReportService(
    this._transactions,
    this._lineItems,
    this._categories,
    this._accounts,
  );

  final TransactionRepository _transactions;
  final LineItemRepository _lineItems;
  final CategoryRepository _categories;
  final AccountRepository _accounts;

  Future<MonthlyCategoryReport> compute({
    required int year,
    required int month,
    String? accountUuid,
    required ReportDirection direction,
  }) async {
    final series = await computeSeries(
      anchorMonth: DateTime(year, month),
      windowMonths: 1,
      accountUuid: accountUuid,
      direction: direction,
    );
    return series.isEmpty ? MonthlyCategoryReport.empty : series.first.report;
  }

  /// The months `[anchor − (windowMonths − 1) … anchor]`, oldest first. A
  /// `null` window starts at the first month that has anything in scope, and
  /// yields nothing at all when there is no such month.
  ///
  /// Months without bookings are present as [MonthlyCategoryReport.empty]: the
  /// forecast needs a contiguous series, and a gap is a real zero.
  ///
  /// Bookings, positions and the category tree are each loaded once for the
  /// whole span — the per-month loop only re-aggregates.
  Future<List<MonthlyReportPoint>> computeSeries({
    required DateTime anchorMonth,
    required int? windowMonths,
    String? accountUuid,
    required ReportDirection direction,
  }) async {
    assert(windowMonths == null || windowMonths > 0);
    final anchor = DateTime(anchorMonth.year, anchorMonth.month);
    final span = await _load(
      anchor: anchor,
      windowMonths: windowMonths,
      accountUuid: accountUuid,
      direction: direction,
    );
    if (span == null) return const [];

    final points = <MonthlyReportPoint>[];
    var cursor = span.start;
    while (!cursor.isAfter(anchor)) {
      final monthBookings = span.byMonth[_monthKey(cursor.year, cursor.month)];
      points.add(
        MonthlyReportPoint(
          year: cursor.year,
          month: cursor.month,
          report: monthBookings == null
              ? MonthlyCategoryReport.empty
              : _reportFrom(
                  monthBookings,
                  span.byBooking,
                  span.roots,
                  span.known,
                ),
        ),
      );
      cursor = DateTime(cursor.year, cursor.month + 1);
    }
    return points;
  }

  /// The span `[fromMonth … toMonth]` rolled up **once**, as a single report.
  ///
  /// Not the twelve monthly trees folded together: the rollup walk already
  /// derives every node's `rollupCents`, and folding would be a second place
  /// for that arithmetic to live and go wrong (ticket 065).
  Future<MonthlyCategoryReport> computeSpan({
    required DateTime fromMonth,
    required DateTime toMonth,
    String? accountUuid,
    required ReportDirection direction,
  }) async {
    final anchor = DateTime(toMonth.year, toMonth.month);
    final windowMonths =
        _monthKey(anchor.year, anchor.month) -
        _monthKey(fromMonth.year, fromMonth.month) +
        1;
    assert(windowMonths > 0);
    final span = await _load(
      anchor: anchor,
      windowMonths: windowMonths,
      accountUuid: accountUuid,
      direction: direction,
    );
    // A fixed window always has its months, so [_load]'s open-window early
    // return cannot fire here.
    return _reportFrom(span!.inScope, span.byBooking, span.roots, span.known);
  }

  /// Both directions of one span, netted per category and sorted by the
  /// magnitude of the result.
  ///
  /// Runs [computeSpan] once per direction and zips by category — the shape
  /// [computeResultSeries] already uses for the month series, so the netting
  /// and the order stay out of the widget (ticket 065).
  Future<YearCategoryReport> computeCategoryResult({
    required DateTime fromMonth,
    required DateTime toMonth,
    String? accountUuid,
  }) async {
    final expenses = await computeSpan(
      fromMonth: fromMonth,
      toMonth: toMonth,
      accountUuid: accountUuid,
      direction: ReportDirection.expenses,
    );
    final income = await computeSpan(
      fromMonth: fromMonth,
      toMonth: toMonth,
      accountUuid: accountUuid,
      direction: ReportDirection.income,
    );

    final rows = <CategoryResultRow>[];
    final seen = <String>{};
    for (final listed in [...expenses.rows, ...income.rows]) {
      if (!seen.add(listed.categoryUuid)) continue;
      final expense = expenses.rowFor(listed.categoryUuid);
      final earning = income.rowFor(listed.categoryUuid);
      rows.add(
        CategoryResultRow(
          categoryUuid: listed.categoryUuid,
          name: listed.name,
          parentCategoryUuid: listed.parentCategoryUuid,
          ownIncomeCents: earning?.ownCents ?? 0,
          ownExpenseCents: expense?.ownCents ?? 0,
          rollupIncomeCents: earning?.rollupCents ?? 0,
          rollupExpenseCents: expense?.rollupCents ?? 0,
        ),
      );
    }

    if (expenses.uncategorizedCents != 0 || income.uncategorizedCents != 0) {
      rows.add(
        CategoryResultRow(
          categoryUuid: null,
          name: null,
          parentCategoryUuid: null,
          ownIncomeCents: income.uncategorizedCents,
          ownExpenseCents: expenses.uncategorizedCents,
          rollupIncomeCents: income.uncategorizedCents,
          rollupExpenseCents: expenses.uncategorizedCents,
        ),
      );
    }

    rows.sort((a, b) => b.netCents.abs().compareTo(a.netCents.abs()));
    return YearCategoryReport(rows);
  }

  /// One load for a whole span: the bookings of one direction, their positions
  /// and the category tree they roll up into.
  ///
  /// `null` means nothing is in scope at all, which only an open window can
  /// report — a fixed one always has its months, empty or not.
  Future<_SpanData?> _load({
    required DateTime anchor,
    required int? windowMonths,
    required String? accountUuid,
    required ReportDirection direction,
  }) async {
    final afterAnchor = DateTime(anchor.year, anchor.month + 1);

    final bookings = <Transaction>[];
    if (accountUuid != null) {
      bookings.addAll(await _transactions.findByAccount(accountUuid));
    } else {
      for (final account in await _accounts.findAll()) {
        bookings.addAll(await _transactions.findByAccount(account.uuid));
      }
    }
    final directional = [
      for (final booking in bookings)
        // Transfers move money between the user's own accounts, so they are
        // neither spending nor income and belong in no total (ticket 032).
        if (booking.kind != TransactionKind.transfer &&
            booking.bookingDate.isBefore(afterAnchor) &&
            _matchesDirection(booking.amountCents, direction))
          booking,
    ];

    final DateTime start;
    if (windowMonths != null) {
      start = DateTime(anchor.year, anchor.month - (windowMonths - 1));
    } else {
      DateTime? earliest;
      for (final booking in directional) {
        if (earliest == null || booking.bookingDate.isBefore(earliest)) {
          earliest = booking.bookingDate;
        }
      }
      if (earliest == null) return null;
      start = DateTime(earliest.year, earliest.month);
    }

    final inScope = [
      for (final booking in directional)
        if (!booking.bookingDate.isBefore(start)) booking,
    ];
    final byMonth = <int, List<Transaction>>{};
    for (final booking in inScope) {
      final key = _monthKey(booking.bookingDate.year, booking.bookingDate.month);
      (byMonth[key] ??= []).add(booking);
    }

    final positions = await _lineItems.findByTransactions([
      for (final booking in inScope) booking.uuid,
    ]);
    final byBooking = <String, List<LineItem>>{};
    for (final position in positions) {
      (byBooking[position.transactionUuid] ??= []).add(position);
    }

    final categories = await _categories.findAll(includeArchived: true);

    return _SpanData(
      start: start,
      inScope: inScope,
      byMonth: byMonth,
      byBooking: byBooking,
      roots: buildCategoryTree(categories),
      known: {for (final category in categories) category.uuid: category},
    );
  }

  /// Income, expenses and their difference for every month of the span, oldest
  /// first.
  ///
  /// Runs [computeSeries] once per direction instead of aggregating a second
  /// time: the figures are the very `totalCents` the table below them shows, so
  /// a result cannot contradict its own rows. The price is one extra load per
  /// recomputation, accepted for a local database with one user (ticket 052).
  ///
  /// Both windows are non-null, so the two series cover the same months in the
  /// same order and can be zipped by index.
  Future<ResultSeries> computeResultSeries({
    required DateTime anchorMonth,
    required int windowMonths,
    String? accountUuid,
  }) async {
    final expenses = await computeSeries(
      anchorMonth: anchorMonth,
      windowMonths: windowMonths,
      accountUuid: accountUuid,
      direction: ReportDirection.expenses,
    );
    final income = await computeSeries(
      anchorMonth: anchorMonth,
      windowMonths: windowMonths,
      accountUuid: accountUuid,
      direction: ReportDirection.income,
    );
    return ResultSeries([
      for (var i = 0; i < expenses.length; i++)
        MonthResult(
          year: expenses[i].year,
          month: expenses[i].month,
          incomeCents: income[i].report.totalCents,
          expenseCents: expenses[i].report.totalCents,
        ),
    ]);
  }

  MonthlyCategoryReport _reportFrom(
    List<Transaction> bookings,
    Map<String, List<LineItem>> positionsByBooking,
    List<CategoryNode> roots,
    Map<String, Category> known,
  ) {
    final ownCents = <String, int>{};
    var uncategorizedCents = 0;
    var totalCents = 0;

    void addUnit(String? categoryUuid, int amountCents) {
      totalCents += amountCents;
      if (categoryUuid == null || !known.containsKey(categoryUuid)) {
        uncategorizedCents += amountCents;
        return;
      }
      ownCents[categoryUuid] = (ownCents[categoryUuid] ?? 0) + amountCents;
    }

    for (final booking in bookings) {
      final items = positionsByBooking[booking.uuid];
      if (items == null || items.isEmpty) {
        addUnit(booking.categoryUuid, booking.amountCents);
        continue;
      }
      for (final item in items) {
        addUnit(effectiveCategoryUuid(item, booking), item.amountCents);
      }
    }

    final rows = <CategoryRow>[];
    for (final root in roots) {
      _collect(root, ownCents, null, rows);
    }
    rows.sort((a, b) => b.rollupCents.compareTo(a.rollupCents));

    return MonthlyCategoryReport(
      rows: rows,
      uncategorizedCents: uncategorizedCents.abs(),
      totalCents: totalCents.abs(),
    );
  }

  /// Appends [node]'s row (when it carries anything) plus its descendants' and
  /// returns the subtree's signed sum.
  int _collect(
    CategoryNode node,
    Map<String, int> ownCents,
    String? parentCategoryUuid,
    List<CategoryRow> out,
  ) {
    final own = ownCents[node.category.uuid] ?? 0;
    final rowsBefore = out.length;
    var rollup = own;
    for (final child in node.children) {
      rollup += _collect(child, ownCents, node.category.uuid, out);
    }
    // A parent netting to zero still needs its row while a descendant has one,
    // or that descendant would have no level to be listed on.
    if (own != 0 || rollup != 0 || out.length > rowsBefore) {
      out.add(_rowFor(node, parentCategoryUuid, own, rollup));
    }
    return rollup;
  }

  CategoryRow _rowFor(
    CategoryNode node,
    String? parentCategoryUuid,
    int own,
    int rollup,
  ) {
    final category = node.category;
    return CategoryRow(
      categoryUuid: category.uuid,
      name: category.name,
      iconName: category.iconName,
      colorHex: category.colorHex,
      ownCents: own.abs(),
      rollupCents: rollup.abs(),
      depth: node.depth,
      parentCategoryUuid: parentCategoryUuid,
    );
  }

  bool _matchesDirection(int amountCents, ReportDirection direction) =>
      switch (direction) {
        ReportDirection.expenses => amountCents < 0,
        ReportDirection.income => amountCents > 0,
      };

  static int _monthKey(int year, int month) => year * 12 + month;
}

/// What one load yields: the span's bookings both as a flat list and bucketed
/// per month, so a caller can aggregate the whole span at once or month by
/// month without loading twice.
class _SpanData {
  const _SpanData({
    required this.start,
    required this.inScope,
    required this.byMonth,
    required this.byBooking,
    required this.roots,
    required this.known,
  });

  /// Oldest month of the span — for an open window, the first one with data.
  final DateTime start;

  final List<Transaction> inScope;
  final Map<int, List<Transaction>> byMonth;
  final Map<String, List<LineItem>> byBooking;
  final List<CategoryNode> roots;
  final Map<String, Category> known;
}
