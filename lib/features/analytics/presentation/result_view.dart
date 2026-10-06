import 'package:flutter/material.dart';

import '../../../core/format/date_format.dart';
import '../../../core/money/money.dart';
import '../domain/result_series.dart';
import '../domain/year_category_report.dart';

/// Column weights shared by the summary line and the month rows below it — the
/// two only read as a table while they use the same ones.
const _labelFlex = 3;
const _figureFlex = 4;

/// Red below zero, green above, and the default colour at zero. The same pair
/// the booking list uses for a signed amount.
Color? netResultColor(BuildContext context, int cents) {
  if (cents < 0) return Theme.of(context).colorScheme.error;
  if (cents > 0) return Colors.green.shade700;
  return null;
}

/// `Einnahmen · Ausgaben · Ergebnis` for one span, in that order.
///
/// The result is shown **with its sign** — the deliberate exception to this
/// screen's magnitudes-only rule, because a result without a sign says nothing
/// (see decisions.md). The figures always cover both directions, so the
/// report's direction filter must not reach them.
class ResultSummaryLine extends StatelessWidget {
  const ResultSummaryLine({super.key, required this.series, this.leadingLabel});

  final ResultSeries series;

  /// Rendered as a first column when set, which is what lets this line double
  /// as the header row of [YearResultView]'s table.
  final String? leadingLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (leadingLabel != null)
            Expanded(
              flex: _labelFlex,
              child: Text(
                leadingLabel!,
                style: theme.textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          _Figure(label: 'Einnahmen', cents: series.incomeCents),
          _Figure(label: 'Ausgaben', cents: series.expenseCents),
          _Figure(label: 'Ergebnis', cents: series.netCents, isResult: true),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.cents,
    this.isResult = false,
  });

  final String label;
  final int cents;
  final bool isResult;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      flex: _figureFlex,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            isResult ? formatCentsEurSigned(cents) : formatCentsEur(cents),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: isResult ? FontWeight.w700 : null,
              color: isResult ? netResultColor(context, cents) : null,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// The twelve months of one year: the year's figures as the header row, then
/// one row per month under them. In year mode this breakdown **is** the table —
/// a category table across twelve months answers a different question.
class YearResultView extends StatelessWidget {
  const YearResultView({
    super.key,
    required this.year,
    required this.series,
    required this.onMonthTap,
  });

  final int year;
  final ResultSeries series;

  /// A row leads back into month mode for that month — seeing an outlier in the
  /// year is the moment its categories are wanted.
  final ValueChanged<MonthResult> onMonthTap;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.only(bottom: 24),
    children: [
      ResultSummaryLine(series: series, leadingLabel: '$year'),
      const Divider(height: 1),
      for (final point in series.points)
        _MonthRow(point: point, onTap: () => onMonthTap(point)),
    ],
  );
}

class _MonthRow extends StatelessWidget {
  const _MonthRow({required this.point, required this.onTap});

  final MonthResult point;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              flex: _labelFlex,
              child: Text(
                monthNamesDe[point.month - 1],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            _Amount(text: formatCentsEur(point.incomeCents), style: muted),
            _Amount(text: formatCentsEur(point.expenseCents), style: muted),
            _Amount(
              text: formatCentsEurSigned(point.netCents),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: netResultColor(context, point.netCents),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Amount extends StatelessWidget {
  const _Amount({required this.text, required this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Expanded(
    flex: _figureFlex,
    child: Text(
      text,
      style: style,
      textAlign: TextAlign.end,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}

/// The root categories of one year: the same three columns as
/// [YearResultView], keyed by category instead of by month.
///
/// The two are cuts of one table rather than two screens, which is why they
/// share the header line and the column weights.
class YearCategoryView extends StatelessWidget {
  const YearCategoryView({
    super.key,
    required this.year,
    required this.series,
    required this.report,
    required this.onCategoryTap,
  });

  final int year;

  /// The year's own three figures — the same ones `Monate` shows, so the two
  /// breakdowns cannot disagree about their header.
  final ResultSeries series;

  final YearCategoryReport report;

  /// Seeing an outlier in the year is the moment its subcategories are wanted.
  /// Only reached for a row that has children.
  final ValueChanged<CategoryResultRow> onCategoryTap;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      ResultSummaryLine(series: series, leadingLabel: '$year'),
      const Divider(height: 1),
    ];
    for (final row in report.childrenOf(null)) {
      final uuid = row.categoryUuid;
      final drillable = uuid != null && report.hasChildren(uuid);
      children.add(
        _CategoryRow(
          label: row.name ?? 'Ohne Kategorie',
          incomeCents: row.rollupIncomeCents,
          expenseCents: row.rollupExpenseCents,
          muted: uuid == null,
          emphasised: drillable,
          onTap: drillable ? () => onCategoryTap(row) : null,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: children,
    );
  }
}

/// One category's children for the same year, under the figures of the row that
/// was tapped.
///
/// Since ticket 051 capped the tree at two levels, every row here is a leaf —
/// none is emphasised and none is tappable.
class YearCategorySubtreeView extends StatelessWidget {
  const YearCategorySubtreeView({
    super.key,
    required this.year,
    required this.parent,
    required this.report,
  });

  final int year;
  final CategoryResultRow parent;
  final YearCategoryReport report;

  @override
  Widget build(BuildContext context) {
    // Only the three figures are read from this series, so the month the point
    // claims never reaches the screen — it exists because that is how a span's
    // figures travel.
    final header = ResultSeries([
      MonthResult(
        year: year,
        month: 12,
        incomeCents: parent.rollupIncomeCents,
        expenseCents: parent.rollupExpenseCents,
      ),
    ]);
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        ResultSummaryLine(series: header, leadingLabel: '$year'),
        const Divider(height: 1),
        // The parent's own amounts, so this row plus the ones below add up to
        // the figure of the row that was tapped.
        _CategoryRow(
          label: '${parent.name!} (direkt)',
          incomeCents: parent.ownIncomeCents,
          expenseCents: parent.ownExpenseCents,
        ),
        for (final row in report.childrenOf(parent.categoryUuid))
          _CategoryRow(
            label: row.name!,
            incomeCents: row.rollupIncomeCents,
            expenseCents: row.rollupExpenseCents,
          ),
      ],
    );
  }
}

/// One category's row. [emphasised] is the whole affordance for "this one goes
/// deeper": a chevron would shrink the label column, which is already the tight
/// case at 360 px.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.label,
    required this.incomeCents,
    required this.expenseCents,
    this.emphasised = false,
    this.muted = false,
    this.onTap,
  });

  final String label;
  final int incomeCents;
  final int expenseCents;
  final bool emphasised;
  final bool muted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final figures = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final netCents = incomeCents - expenseCents;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              flex: _labelFlex,
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: emphasised ? FontWeight.w600 : null,
                  color: muted ? theme.colorScheme.onSurfaceVariant : null,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            _Amount(text: formatCentsEur(incomeCents), style: figures),
            _Amount(text: formatCentsEur(expenseCents), style: figures),
            _Amount(
              text: formatCentsEurSigned(netCents),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: netResultColor(context, netCents),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
