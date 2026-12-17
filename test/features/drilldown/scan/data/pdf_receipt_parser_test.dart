import 'package:budget_view/features/drilldown/scan/data/pdf_receipt_parser.dart';
import 'package:budget_view/features/drilldown/scan/data/receipt_pdf_words.dart';
import 'package:budget_view/features/drilldown/scan/domain/receipt_line_item_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import 'picnic_pdf_fixture.dart';

const double _height = 8;
const double _charWidth = 6;
const double _priceLeft = 430;

/// Words from (left, top, text) triples, all on page 0 at a shared [height] —
/// the median height the parser derives its clustering tolerance from.
List<ReceiptWord> _words(
  List<(double, double, String)> specs, {
  double height = _height,
}) => [
  for (final (left, top, text) in specs)
    ReceiptWord(
      page: 0,
      left: left,
      top: top,
      width: text.length * _charWidth,
      height: height,
      text: text,
    ),
];

/// A printed price as three separate words: the integer, a period slightly
/// below its baseline and the cents slightly above it — reassembled left to
/// right, the last two digits are the cents.
List<ReceiptWord> _priceBand({
  required double top,
  required int amount,
  required int cents,
  double left = _priceLeft,
  double height = _height,
}) {
  final integerText = '$amount';
  final centsText = cents.toString().padLeft(2, '0');
  return [
    ReceiptWord(
      page: 0,
      left: left,
      top: top,
      width: integerText.length * _charWidth,
      height: height,
      text: integerText,
    ),
    ReceiptWord(
      page: 0,
      left: left + _charWidth,
      top: top + 1,
      width: _charWidth * 0.5,
      height: height,
      text: '.',
    ),
    ReceiptWord(
      page: 0,
      left: left + 11,
      top: top - 1,
      width: centsText.length * _charWidth,
      height: height,
      text: centsText,
    ),
  ];
}

void main() {
  test(
    'clusters a two-line item by vertical proximity and splits on a far gap',
    () {
      final words = [
        ..._words([(212, 100, 'Apfel'), (212, 110, 'Rot')]),
        ..._priceBand(top: 119, amount: 1, cents: 99),
        ..._words([(212, 160, 'Banane')]),
        ..._priceBand(top: 163, amount: 2, cents: 99),
      ];

      final result = parseReceiptPdf(words);

      expect(result.candidates, hasLength(2));
      expect(result.candidates[0].description, 'Apfel Rot');
      expect(result.candidates[0].amountCents, 199);
      expect(result.candidates[1].description, 'Banane');
      expect(result.candidates[1].amountCents, 299);
    },
  );

  test(
    'reassembles a price from its separate integer, cents and period words',
    () {
      final words = [
        ..._words([(212, 100, 'Testartikel')]),
        ..._priceBand(top: 100, amount: 3, cents: 79),
      ];

      final candidate = parseReceiptPdf(words).candidates.single;

      expect(candidate.amountCents, 379);
    },
  );

  test('takes the bottom-most price band when a block holds two', () {
    final words = [
      ..._words([(212, 100, 'Testartikel')]),
      ..._priceBand(top: 103, amount: 5, cents: 99), // struck-through original
      ..._priceBand(
        top: 116,
        amount: 3,
        cents: 79,
      ), // the price that replaced it
    ];

    final candidate = parseReceiptPdf(words).candidates.single;

    expect(candidate.amountCents, 379);
  });

  test('reads a lone number at the left edge of a block as the quantity', () {
    final words = [
      ..._words([(149, 100, '2'), (212, 100, 'Apfel')]),
      ..._priceBand(top: 100, amount: 1, cents: 99),
    ];

    final candidate = parseReceiptPdf(words).candidates.single;

    expect(candidate.quantity, 2);
    expect(candidate.description, 'Apfel');
  });

  test('keeps a number glued to its own word out of the quantity field', () {
    final words = [
      ..._words([
        (212, 100, 'Röstkaffee'),
        (290, 100, '1'),
        (300, 100, 'Stück'),
      ]),
      ..._priceBand(top: 100, amount: 4, cents: 49),
    ];

    final candidate = parseReceiptPdf(words).candidates.single;

    expect(candidate.quantity, isNull);
    expect(candidate.description, 'Röstkaffee 1 Stück');
  });

  test('glues a ligature break but keeps a real space', () {
    final words = [
      ..._words([
        (212, 100, 'Bio'),
        (234, 100, 'Röstkaf'), // normal gap: stays a separate word
        (276, 100, 'fee'), // zero gap: the PDF split mid-word
      ]),
      ..._priceBand(top: 100, amount: 5, cents: 99),
    ];

    final candidate = parseReceiptPdf(words).candidates.single;

    expect(candidate.description, 'Bio Röstkaffee');
  });

  test('drops a block with no amount, like an address', () {
    final words = _words([(212, 100, 'Musterstraße'), (212, 111, '12')]);

    final result = parseReceiptPdf(words);

    expect(result.candidates, isEmpty);
  });

  test(
    'reads the total and credits, and drops a row above the printed total',
    () {
      final words = [
        ..._words([(212, 100, 'Apfel')]),
        ..._priceBand(top: 100, amount: 1, cents: 99),
        ..._words([(212, 140, 'Gesamtbetrag')]),
        ..._priceBand(top: 140, amount: 20, cents: 50),
        ..._words([(212, 180, 'Eingereichtes'), (300, 180, 'Geld')]),
        ..._priceBand(top: 180, amount: 50, cents: 0),
        ..._words([(212, 220, 'Bestellnummer')]),
        ..._priceBand(top: 220, amount: 99, cents: 99), // more than the total
      ];

      final result = parseReceiptPdf(words);

      expect(result.printedTotalCents, 2050);
      expect(result.creditCents, 5000);
      expect(result.expectedPositionSumCents, 7050);
      expect(result.candidates, hasLength(1));
      expect(result.candidates.single.description, 'Apfel');
      expect(result.candidates.single.amountCents, 199);
    },
  );

  test('skips subtotal, tax and savings rows', () {
    final words = [
      ..._words([(212, 100, 'Zwischensumme')]),
      ..._priceBand(top: 100, amount: 10, cents: 0),
      ..._words([(212, 140, 'Mwst')]),
      ..._priceBand(top: 140, amount: 1, cents: 90),
      ..._words([(212, 180, 'Du'), (234, 180, 'sparst')]),
      ..._priceBand(top: 180, amount: 2, cents: 50),
    ];

    final result = parseReceiptPdf(words);

    expect(result.candidates, isEmpty);
  });

  test('an empty word list produces an empty result without throwing', () {
    final result = parseReceiptPdf(const []);

    expect(result.candidates, isEmpty);
    expect(result.printedTotalCents, isNull);
    expect(result.creditCents, 0);
    expect(result.undeliveredCents, 0);
  });

  group('a real Picnic invoice (ticket 061)', () {
    late ReceiptParseResult result;

    setUp(() => result = parseReceiptPdf(picnicInvoiceWords()));

    int sumOfPositions() => result.candidates.fold(
      0,
      (sum, candidate) => sum + (candidate.amountCents ?? 0),
    );

    List<LineItemCandidate> matching(String fragment) {
      final needle = fragment.toLowerCase();
      return [
        for (final candidate in result.candidates)
          if (candidate.description.toLowerCase().contains(needle)) candidate,
      ];
    }

    test('expects Gesamtbetrag + undelivered + credits', () {
      expect(result.printedTotalCents, 12091);
      expect(result.creditCents, 39);
      // The one article below the subtotal: 3,90 €, announced as undelivered.
      expect(result.undeliveredCents, 390);
      // 120,91 + 3,90 + 0,39 — the debit the positions belong to, not the
      // printed total the invoice shows (ADR 0157).
      expect(result.expectedPositionSumCents, 12520);
    });

    test('keeps the undelivered article once, as the row the debit paid for', () {
      // It is printed twice: once bought above the subtotal, once refunded
      // below it. The terminator removes the lower one.
      expect(matching('Orangenlimonade'), hasLength(1));
      expect(matching('Orangenlimonade').single.amountCents, 390);
      // Nothing from below the subtotal survives: the mail footer's URL
      // reassembles into an amount, and the deposit credit sits there too.
      expect(matching('mail.google.com'), isEmpty);
    });

    test('still reads 14,15 € too much, for reasons ticket 069 owns', () {
      // 061 fixed the terminator and the checksum. What remains is a different
      // class of defect in the same document — a price-tag note as its own row
      // (2,49 €), a `Bündel-Bonus` discount counted as a position (10,36 €) and
      // blocks split mid-description. Pinned rather than hidden: when 069 lands
      // this expectation fails and has to be rewritten, which is the point.
      expect(result.candidates, hasLength(40));
      expect(sumOfPositions(), 13935);
      expect(sumOfPositions() - result.expectedPositionSumCents!, 1415);
    });

    test('counts the charged deposit once, from its printed summary row', () {
      final deposit = [
        for (final candidate in result.candidates)
          if (candidate.amountCents == 489) candidate,
      ];

      expect(deposit, hasLength(1));
      expect(deposit.single.description, startsWith('Pfand'));
      // 4,50 + 0,39 are its breakdown, not positions of their own.
      expect(matching('Flaschen'), isEmpty);
      expect(matching('Tüten'), isEmpty);
    });

    test('keeps Eingereichtes Pfand a credit, never a position', () {
      // Ticket 043's rule, pinned here because the terminator sits above this
      // row: losing it would turn a credit into a dropped line in silence.
      expect(result.creditCents, 39);
      expect(matching('Eingereichtes'), isEmpty);
    });
  });
}
