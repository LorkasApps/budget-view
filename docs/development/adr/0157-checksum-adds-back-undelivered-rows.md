---
title: "A parsed receipt is checked against the printed total plus undelivered rows and credits, not against the printed total alone"
date: 2026-12-17
tags:
  - adr
description: An invoice that refunds an undelivered article prints a total below the debit it belongs to, so the checksum adds those rows back; the item list is closed by the printed subtotal, positionally rather than by a skip vocabulary.
---

# 0157 — The checksum adds back undelivered rows and credits

**Status:** Accepted, 2026-12-17

## Context

Ticket 033 validates a parsed PDF against the document's printed total, on the assumption that the
total equals what the account was charged. A real Picnic invoice (5 pages, text layer, dumped
2026-09-08) breaks that assumption.

The invoice announces products it could not deliver under a `Hoppla, etwas ist schiefgegangen`
block and prints one such article at 3,90 € with the sub-line `Ersatz und Geld zurück`. Picnic
charges the full order and refunds that article as a **separate** credit transaction on the same
day — confirmed against the account for this order. So the printed `Gesamtbetrag` of 120,91 € is
3,90 € lower than the 124,81 € debit the positions actually belong to.

The parser read 39 positions summing 129,10 € against that 120,91 €, warned, and two of the kept
rows documented no purchase. The arithmetic resolves cleanly:

```
129,10  parser sum
−  3,90  the Hoppla / Ersatz und Geld zurück row
= 125,20  positions

120,91  printed Gesamtbetrag
+  3,90  the undelivered article, which the debit did include
= 124,81  the actual debit — the booking
+  0,39  Eingereichtes Pfand credit
= 125,20  expected
```

Two separate questions sit inside that: which rows are positions, and what the positions must add
up to.

## Decision

**The expected sum is `Gesamtbetrag + Σ(undelivered) + Σ(credits)`.** It stays
document-internal, so the parser still needs nothing but the PDF. Validating against the booking
amount instead was rejected: it would hand the parser a transaction it never sees today, and the
parser's independence from the booking is what makes its disagreement worth reading.

**The item list is closed by the printed subtotal, positionally.** A `Zwischensumme` row ends the
basket; every row below it is invoice, not article. The rule reads the row's index in document
order rather than its geometry, since the rows are already sorted page-then-baseline, and the last
subtotal wins so that a document printing one per section (ticket 062) ends at the final one.

**Undelivered rows are identified by position, not by vocabulary.** Below the terminator, a row
carrying an amount that is neither a total, nor a credit, nor in the parser's existing skip list is
an undelivered article. Ticket 061's own wording called this "the `Hoppla` detection", which would
have meant matching that word — and the same ticket forbids a growing skip vocabulary, because 055
showed a misspelled label defeats a word list. The positional reading satisfies both and needs no
new word at all. The deviation from the ticket's wording is deliberate and recorded in 061.

**A charged deposit stays an article.** `Pfand 4,89` sits above the terminator and remains one
position, at the granularity the invoice prints it; `Flaschen 4,50` and `Tüten 0,39` stay skipped as
its breakdown. The money moves in both directions — charged when the goods are bought, credited
when the containers come back — and the document shows that symmetry itself. `Eingereichtes Pfand`
remains a credit, which ticket 043 decided and which a regression test pins, because the terminator
now sits above that row.

**`positionBudgetCents` takes `undeliveredCents` as a required named argument.** A parser that
cannot see undelivered rows has to say so: defaulting it to zero would silently reinstate the
printed total as the checksum, and the failure would surface as a false warning on exactly the
document the rule exists for. The OCR parser passes zero explicitly, because a photographed receipt
has no invoice region below a subtotal.

## Consequences

An invoice **without** an undelivered block is unaffected: the sum reduces to printed total plus
credits, which is what 033 defined. The deviation only engages where the document itself prints the
evidence for it.

The positional terminator costs nothing in vocabulary but assumes a document that prints a subtotal
at all. One that does not keeps the previous behaviour, since the terminator then falls past the
last row.

A row below the terminator that is not an undelivered article — a tip, a delivery fee printed late —
would be counted as undelivered and inflate the expected sum. That is accepted: it is visible as a
mismatch rather than as a silently dropped position, and no real document has shown the shape.

`Zwischensumme 128,79` reconciles against neither figure and is explicitly not a checksum. It stays
a lead for 062's per-section subtotals.

The refund remains unlinked to the order: Picnic books it as its own income transaction, so the
month shows a 3,90 € income with no visible relation to the 124,81 € expense. Tying the two together
is Transaction-domain work and is out of scope here.

## Evidence

- `lib/features/drilldown/scan/data/pdf_receipt_parser.dart:146` — `_itemListEnd`, the positional
  terminator and the last-subtotal-wins rule
- `lib/features/drilldown/scan/data/pdf_receipt_parser.dart:94` — the undelivered sum, taken below
  the terminator without a sender word
- `lib/features/drilldown/scan/data/pdf_receipt_parser.dart:121` — the candidate loop, where a row
  past the terminator leaves
- `lib/features/drilldown/scan/data/pdf_receipt_parser.dart:156` — `_isInvoiceFurniture`, the one
  predicate both loops share
- `lib/features/drilldown/scan/domain/receipt_row_rules.dart:47` — `statesReceiptSubtotal`
- `lib/features/drilldown/scan/domain/receipt_row_rules.dart:57` — `positionBudgetCents` and why
  `undeliveredCents` is required
- `lib/features/drilldown/scan/domain/receipt_line_item_parser.dart:133` —
  `ReceiptParseResult.undeliveredCents` and the `expectedPositionSumCents` getter below it
- `lib/features/drilldown/scan/data/heuristic_receipt_line_item_parser.dart:110` — the OCR parser
  stating zero
- `test/features/drilldown/scan/data/pdf_receipt_parser_test.dart` — the real invoice reconciled at
  125,20 €, the deposit counted once and the `Eingereichtes Pfand` regression
- `test/features/drilldown/scan/data/picnic_pdf_fixture.dart` — the coordinates, generated from the
  dump by `.claude/helper/pdf_dump_to_fixture.py`
