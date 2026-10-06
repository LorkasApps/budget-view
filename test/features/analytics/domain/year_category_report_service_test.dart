import 'dart:io';

import 'package:budget_view/core/persistence/isar_db.dart';
import 'package:budget_view/core/sync/local_sync_adapter.dart';
import 'package:budget_view/features/account/data/account.dart';
import 'package:budget_view/features/account/data/account_type.dart';
import 'package:budget_view/features/account/domain/account_repository.dart';
import 'package:budget_view/features/analytics/domain/monthly_category_report.dart';
import 'package:budget_view/features/analytics/domain/monthly_category_report_service.dart';
import 'package:budget_view/features/analytics/domain/year_category_report.dart';
import 'package:budget_view/features/category/data/category.dart';
import 'package:budget_view/features/category/domain/category_repository.dart';
import 'package:budget_view/features/drilldown/domain/line_item_repository.dart';
import 'package:budget_view/features/transaction/data/transaction.dart';
import 'package:budget_view/features/transaction/domain/transaction_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';

void main() {
  late Directory tempDir;
  late Isar isar;
  late AccountRepository accounts;
  late TransactionRepository transactions;
  late LineItemRepository lineItems;
  late CategoryRepository categories;
  late MonthlyCategoryReportService service;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('budgetview_yearcat_');
    isar = await openAppIsar(directory: tempDir.path);
    final sync = LocalSyncAdapter(isar);
    accounts = AccountRepository(isar, sync);
    transactions = TransactionRepository(isar, sync);
    lineItems = LineItemRepository(isar, sync, transactions);
    categories = CategoryRepository(isar, sync, transactions);
    service = MonthlyCategoryReportService(
      transactions,
      lineItems,
      categories,
      accounts,
    );
  });

  tearDown(() async {
    await isar.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<Account> account({String name = 'Giro'}) => accounts.save(
    Account()
      ..name = name
      ..type = AccountType.giro
      ..openingBalanceCents = 0
      ..openingDate = DateTime(2026, 1, 1),
  );

  Future<Category> category(String name, {String? parentUuid}) =>
      categories.save(
        Category()
          ..name = name
          ..parentUuid = parentUuid,
      );

  Future<Transaction> booking({
    required String accountUuid,
    required int amountCents,
    String? categoryUuid,
    DateTime? bookingDate,
    String description = 'REWE',
    TransactionKind kind = TransactionKind.regular,
  }) => transactions.save(
    Transaction()
      ..accountUuid = accountUuid
      ..amountCents = amountCents
      ..bookingDate = bookingDate ?? DateTime(2026, 8, 12)
      ..categoryUuid = categoryUuid
      ..description = description
      ..kind = kind,
  );

  Future<YearCategoryReport> year2026({String? accountUuid}) =>
      service.computeCategoryResult(
        fromMonth: DateTime(2026, 1),
        toMonth: DateTime(2026, 12),
        accountUuid: accountUuid,
      );

  test('a span rolls up every month, not only the anchor', () async {
    final giro = await account();
    final food = await category('Lebensmittel');
    await booking(
      accountUuid: giro.uuid,
      amountCents: -30000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 2, 3),
    );
    await booking(
      accountUuid: giro.uuid,
      amountCents: -60000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 9, 17),
    );

    final span = await service.computeSpan(
      fromMonth: DateTime(2026, 1),
      toMonth: DateTime(2026, 12),
      direction: ReportDirection.expenses,
    );

    expect(span.rowFor(food.uuid)!.rollupCents, 90000);
    expect(span.totalCents, 90000);
  });

  test('a refund nets against an expense in the same category', () async {
    final giro = await account();
    final food = await category('Lebensmittel');
    await booking(
      accountUuid: giro.uuid,
      amountCents: -90000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 3, 4),
    );
    await booking(
      accountUuid: giro.uuid,
      amountCents: 5000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 6, 9),
      description: 'Rückzahlung',
    );

    final row = (await year2026()).rowFor(food.uuid)!;

    expect(row.rollupExpenseCents, 90000);
    expect(row.rollupIncomeCents, 5000);
    expect(row.netCents, -85000);
  });

  test('a parent carries its children in both directions', () async {
    final giro = await account();
    final food = await category('Lebensmittel');
    final market = await category('Supermarkt', parentUuid: food.uuid);
    await booking(
      accountUuid: giro.uuid,
      amountCents: -10000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 1, 8),
    );
    await booking(
      accountUuid: giro.uuid,
      amountCents: -40000,
      categoryUuid: market.uuid,
      bookingDate: DateTime(2026, 4, 8),
    );
    await booking(
      accountUuid: giro.uuid,
      amountCents: 1000,
      categoryUuid: market.uuid,
      bookingDate: DateTime(2026, 5, 8),
      description: 'Pfand',
    );

    final report = await year2026();
    final parent = report.rowFor(food.uuid)!;

    expect(parent.rollupExpenseCents, 50000);
    expect(parent.rollupIncomeCents, 1000);
    expect(parent.netCents, -49000);
    expect(parent.ownNetCents, -10000);
    expect(report.hasChildren(food.uuid), isTrue);
    expect(report.hasChildren(market.uuid), isFalse);
  });

  test('ohne Kategorie is a single netted row at top level', () async {
    final giro = await account();
    await booking(
      accountUuid: giro.uuid,
      amountCents: -4500,
      bookingDate: DateTime(2026, 2, 2),
    );
    await booking(
      accountUuid: giro.uuid,
      amountCents: 500,
      bookingDate: DateTime(2026, 3, 2),
      description: 'Gutschrift',
    );

    final report = await year2026();
    final loose = report.rows.where((row) => row.categoryUuid == null);

    expect(loose, hasLength(1));
    expect(loose.single.name, isNull);
    expect(loose.single.netCents, -4000);
    expect(report.childrenOf(null), contains(loose.single));
  });

  test('rows sort by the magnitude of the result, not by its sign', () async {
    final giro = await account();
    final salary = await category('Gehalt');
    final rent = await category('Wohnen');
    final food = await category('Lebensmittel');
    await booking(
      accountUuid: giro.uuid,
      amountCents: 360000,
      categoryUuid: salary.uuid,
      bookingDate: DateTime(2026, 1, 30),
      description: 'Lohn',
    );
    await booking(
      accountUuid: giro.uuid,
      amountCents: -120000,
      categoryUuid: rent.uuid,
      bookingDate: DateTime(2026, 1, 2),
      description: 'Miete',
    );
    await booking(
      accountUuid: giro.uuid,
      amountCents: -90000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 7, 7),
    );
    await booking(
      accountUuid: giro.uuid,
      amountCents: 5000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 8, 7),
      description: 'Rückzahlung',
    );

    final report = await year2026();

    expect(report.rows.map((row) => row.name).toList(), [
      'Gehalt',
      'Wohnen',
      'Lebensmittel',
    ]);
    expect(report.rowFor(salary.uuid)!.rollupExpenseCents, 0);
    expect(report.rowFor(salary.uuid)!.netCents, 360000);
  });

  test('a year without bookings has no rows', () async {
    await account();

    final report = await year2026();

    expect(report.isEmpty, isTrue);
  });

  test('a transfer counts in neither direction', () async {
    final giro = await account();
    final extra = await account(name: 'Extra');
    final food = await category('Lebensmittel');
    await booking(
      accountUuid: giro.uuid,
      amountCents: -90000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 5, 5),
    );
    await booking(
      accountUuid: giro.uuid,
      amountCents: -50000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 5, 6),
      description: 'Umbuchung',
      kind: TransactionKind.transfer,
    );
    await booking(
      accountUuid: extra.uuid,
      amountCents: 50000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 5, 6),
      description: 'Umbuchung',
      kind: TransactionKind.transfer,
    );

    final row = (await year2026()).rowFor(food.uuid)!;

    expect(row.rollupExpenseCents, 90000);
    expect(row.rollupIncomeCents, 0);
  });

  test('the account filter applies to the category breakdown', () async {
    final giro = await account();
    final extra = await account(name: 'Extra');
    final food = await category('Lebensmittel');
    await booking(
      accountUuid: giro.uuid,
      amountCents: -90000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 5, 5),
    );
    await booking(
      accountUuid: extra.uuid,
      amountCents: -1000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 5, 5),
    );

    final all = await year2026();
    final giroOnly = await year2026(accountUuid: giro.uuid);

    expect(all.rowFor(food.uuid)!.rollupExpenseCents, 91000);
    expect(giroOnly.rowFor(food.uuid)!.rollupExpenseCents, 90000);
  });

  test("a category's figures are what its twelve months contribute", () async {
    final giro = await account();
    final food = await category('Lebensmittel');
    for (final month in [2, 7, 11]) {
      await booking(
        accountUuid: giro.uuid,
        amountCents: -30000,
        categoryUuid: food.uuid,
        bookingDate: DateTime(2026, month, 14),
      );
    }

    await booking(
      accountUuid: giro.uuid,
      amountCents: 5000,
      categoryUuid: food.uuid,
      bookingDate: DateTime(2026, 4, 14),
      description: 'Rückzahlung',
    );

    Future<int> summedOver(ReportDirection direction) async {
      final months = await service.computeSeries(
        anchorMonth: DateTime(2026, 12),
        windowMonths: 12,
        direction: direction,
      );
      return months.fold<int>(
        0,
        (sum, point) => sum + (point.report.rowFor(food.uuid)?.rollupCents ?? 0),
      );
    }

    final row = (await year2026()).rowFor(food.uuid)!;

    expect(await summedOver(ReportDirection.expenses), 90000);
    expect(await summedOver(ReportDirection.income), 5000);
    expect(row.rollupExpenseCents, 90000);
    expect(row.rollupIncomeCents, 5000);
    expect(row.netCents, -85000);
  });
}
