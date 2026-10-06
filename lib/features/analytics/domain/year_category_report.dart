/// One category's whole span: both directions side by side instead of one at a
/// time, which is what lets the two net against each other.
///
/// Carries no icon, colour or depth — the year breakdown is a table without a
/// donut, and the only structure it needs is [parentCategoryUuid].
class CategoryResultRow {
  const CategoryResultRow({
    required this.categoryUuid,
    required this.name,
    required this.parentCategoryUuid,
    required this.ownIncomeCents,
    required this.ownExpenseCents,
    required this.rollupIncomeCents,
    required this.rollupExpenseCents,
  });

  /// `null` for the units whose category is missing or gone. That row sorts in
  /// by magnitude here rather than being pinned first as in month mode — a
  /// small remainder does not deserve the top of a yearly table.
  final String? categoryUuid;

  /// `null` exactly when [categoryUuid] is: the uncategorized row has no
  /// category to name, and the label for it belongs to the view.
  final String? name;

  /// Parent within the built tree — `null` for a row at top level, as it is for
  /// the uncategorized row.
  final String? parentCategoryUuid;

  /// Magnitudes, as the directional reports carry them.
  final int ownIncomeCents;
  final int ownExpenseCents;
  final int rollupIncomeCents;
  final int rollupExpenseCents;

  /// Income against expenses for this category and its descendants. The
  /// subtraction is the only place a sign is made, as in `MonthResult`.
  int get netCents => rollupIncomeCents - rollupExpenseCents;

  /// The same figure without descendants — what the `(direkt)` row shows.
  int get ownNetCents => ownIncomeCents - ownExpenseCents;
}

/// The categories of one span, sorted by the magnitude of their result.
///
/// Flat for the same reason `MonthlyCategoryReport` is: the screen slices it by
/// [childrenOf] per drilldown level.
class YearCategoryReport {
  const YearCategoryReport(this.rows);

  static const empty = YearCategoryReport(<CategoryResultRow>[]);

  /// Whatever moved the span most stands on top, in either direction, so the
  /// biggest earner and the biggest cost end up as neighbours.
  final List<CategoryResultRow> rows;

  bool get isEmpty => rows.isEmpty;

  List<CategoryResultRow> childrenOf(String? parentCategoryUuid) => [
    for (final row in rows)
      if (row.parentCategoryUuid == parentCategoryUuid) row,
  ];

  bool hasChildren(String categoryUuid) =>
      rows.any((row) => row.parentCategoryUuid == categoryUuid);

  CategoryResultRow? rowFor(String categoryUuid) {
    for (final row in rows) {
      if (row.categoryUuid == categoryUuid) return row;
    }
    return null;
  }
}
