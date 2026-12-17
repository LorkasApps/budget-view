# A Picnic PDF counts undelivered products and the deposit as positions

| Field | Value |
|-------|-------|
| **Type** | Bug |
| **Epic** | Drilldown |
| **Domain** | Drilldown |
| **Blocked By** | None |
| **Severity** | Medium |
| **Status** | Done |

## Description
A real Picnic PDF (5 pages, text layer present) was pushed through `test/tool/receipt_pdf_dump_test.dart` on 2026-09-08. The
parser reads 39 positions summing **129,10 €** against a printed `Gesamtbetrag` of **120,91 €** — the checksum warning fires,
and two of those rows document no purchase at all.

This is independent of the section feature (062): it happens on every Picnic PDF, section-aware or not.

## What the dump says
Word coordinates from `.claude/tmp/picnic_pdf_words.tsv` (gitignored, does not persist — the fixture built from it is the
artifact that stays; same handling as 055's OCR dump). **Page numbers below are 1-based**, the dump's `page` column is
0-based: the `Zwischensumme` row is `page 3` in the TSV.

**The document has a clean terminator.** `Zwischensumme` (page 4, `top 617.4`) closes the item list at **128,79 €**. Everything
below it belongs to the invoice, not to the basket:

| Page | `top` | Content | Value |
|------|-------|---------|-------|
| 4 | 507–554 | `Pfand` / `Flaschen` / `Tüten` | 4,89 € = 4,50 € + 0,39 € |
| 4 | 617 | `Zwischensumme` | 128,79 € |
| 4 | 668–695 | `Hoppla, etwas ist schiefgegangen. Leider können wir diese Produkte nicht liefern.` | — |
| 4 | 736–744 | one article row, sub-line `Ersatz und Geld zurück` | 3,90 € |
| 4 | 794 | `Eingereichtes Pfand` | 0,39 € |
| 5 | 114–141 | `Pfand-tastisch! Danke, dass du deine Tüten abgegeben hast.` | — |
| 5 | 192 | `Gesamtbetrag` | 120,91 € |
| 5 | 225–255 | `Mwst 7% (€75.48)` / `Mwst 19% (€29.89)` | 5,xx € each |

**Two rows the parser keeps that it should not:**

1. **`Pfand 4,89 €` becomes a position.** It is the deposit block's own total (`Flaschen 4,50` + `Tüten 0,39`), printed as a
   summary row, not as an article. Whether the deposit is *money the user paid* is a separate question — see below.
2. **The undelivered article becomes a position.** `Hoppla …` announces products that could not be delivered; the row beneath
   it costs 3,90 € and carries the sub-line `Ersatz und Geld zurück`. The same article also appears as a real position earlier
   (`Gut&Günstig Orangenlimonade 6 x 1,5L`, also 3,90 €), so the document lists it twice — once bought, once refunded.

**The arithmetic, resolved 2026-10-06.** Reported: `sum 12910`, `printed total 12091`, `credits 39`,
`expected position sum 12130`, `MISMATCH by 780`. `Eingereichtes Pfand 0,39` is read correctly as the credit (043's rule
working), and the charged deposit of 4,89 € is not a defect at all — see the decision below.

The 7,80 € is **two unrelated 3,90 €**, and only one of them is a parser defect:

| Amount | What it is |
|--------|-----------|
| 3,90 € | The `Hoppla` row counted as a position — the one spurious row |
| 3,90 € | `Gesamtbetrag` understating the debit, because the refund left the invoice but not the payment |

```
129,10  parser sum
−  3,90  the Hoppla / Ersatz und Geld zurück row
= 125,20  positions

120,91  printed Gesamtbetrag
+  3,90  the undelivered article, which the debit did include
= 124,81  the actual PayPal debit — the booking
+  0,39  Eingereichtes Pfand credit
= 125,20  expected
```

**Why the debit is higher than the printed total.** Picnic charges the full order, then refunds an undelivered article as a
*separate* credit transaction on the same day — confirmed against the account for this order. The invoice prints the net
`Gesamtbetrag`, so for any order containing a `Hoppla` block the printed total is **lower than the booking it attaches to**.
The undelivered article therefore has to stay a position: the money left the account, and it comes back as its own
transaction, not as a correction of this one.

`Zwischensumme 128,79` does not reconcile against either figure and stays a lead for 062's per-section subtotals — it is
explicitly not a checksum.

## The charged deposit is a position — settled 2026-10-06
**A charged deposit is an article.** The money moves in both directions: an expense when the goods are bought, an income when
the containers are handed back. The document shows that symmetry directly — `Tüten 0,39` is charged on page 4, and
`Eingereichtes Pfand 0,39` is credited below at `top 794`.

This does not disturb `decisions.md` (2026-08-21): `Eingereichtes Pfand` stays a **credit**, subtracted from the expected sum
and never a position (043, pinned by the regression test in the ACs below). The settled rule covers the *charged* direction
only, which that decision never addressed.

Note that the terminator does not reach this block: `Pfand` / `Flaschen` / `Tüten` sit at `top 507–554`, **above**
`Zwischensumme` at `617`, so they are inside the item-list region and need this decision rather than a geometry rule.

**Granularity: the printed summary row.** The deposit is kept as the single `Pfand 4,89` row the parser already reads, not
split into `Flaschen 4,50` + `Tüten 0,39`. No sub-row parsing is added — the fix in this block is a reclassification, not new
geometry. The consequence is accepted deliberately: a later `Eingereichtes Pfand` credit cannot be matched against the
container it came back from, because the charged side is one lump.

## The checksum is no longer the printed total — settled 2026-10-06
033 validates a parsed PDF against the printed total. That holds only for an invoice whose total equals the payment, which a
`Hoppla` invoice is not. The expected sum becomes:

```
expected = Gesamtbetrag + Σ(undelivered rows) + Σ(credits)
```

Document-internal, so the parser still needs nothing but the PDF, and it reuses the `Hoppla` detection the row fix requires
anyway. The alternative — validating against the booking amount — was rejected because it would hand the parser a transaction
it never sees today.

This is a deliberate deviation from 033 and gets its own ADR, not a quiet edit of the parser.

## Acceptance Criteria
- [x] `Zwischensumme` terminates the item list: no row printed below it becomes a position
- [x] The `Hoppla …` block and its `Ersatz und Geld zurück` row are out of the positions, and their article is still present
      **once** — the earlier row, which the debit paid for
- [x] The expected sum is `Gesamtbetrag + undelivered + credits`, so this invoice expects 125,20 € instead of 121,30 €. An
      invoice **without** a `Hoppla` block keeps validating against `Gesamtbetrag` + credits exactly as 033 defined. The
      warning still fires on this document, for 069's reasons — the *expectation* is what this ticket owns
- [x] An ADR records the checksum change against 033, with the 125,20 € arithmetic as its evidence — ADR 0157
- [x] The charged deposit ends up as **exactly one** position of 4,89 €, from the printed `Pfand` row (page 4, `top 507`).
      `Flaschen 4,50` and `Tüten 0,39` are its breakdown and must not add positions of their own — the reconciliation
      established that both were already in the PDF parser's skip list, so no change was needed and 4,89 € is counted once
- [x] The 39 candidates are reconciled row by row against the dump — done, and it refuted the ticket's own baseline. The
      reading today is **40 positions at 139,35 €**, not 39 at 129,10 €: 055 changed the cents reassembly after this ticket was
      written, so the figures above are a 2026-09-08 snapshot. The `Hoppla` row is removed as specified and nothing is absorbed
      into a rounding, but the positions do **not** reach 125,20 € — a price-tag note (2,49 €), a `Bündel-Bonus` discount
      (10,36 €) and two blocks split mid-description account for most of the remaining 14,15 €. That is a different class of
      defect and became **069**; this ticket's own rules are verified against the measured figures instead
- [x] `Eingereichtes Pfand` keeps working as a credit (043) — a regression test pins it
- [x] The rule is a **terminator plus geometry**, not a growing skip vocabulary: 055 showed a misspelled label defeats a word
      list, and `decisions.md` (2026-08-21) rejected vocabulary for page furniture on the PDF path. Not one word was added,
      including for the undelivered rows — see the deviation section below
- [x] The fixture is built from the real dump's coordinates, generated rather than typed, like 055's
- [x] `make check` green — 713 passed, 6 skipped (the `TR_PDF` dump harness)

## Out of Scope
- Section splitting and per-section subtotals — that is 062
- Linking the refund to the order. Picnic books the refund for an undelivered article as its **own** income transaction on the
  same day, so the month shows a 3,90 € income with no visible relation to the 124,81 € expense. Nothing in the app ties the
  two together, and matching them is Transaction-domain work closer to 032 than to a parser fix. Worth its own spec; not this
  one
- The OCR path: this document has a text layer, and its summary vocabulary (`Zwischensumme`, `Gesamtbetrag`) differs from the
  app-screenshot receipt of 055 (`Bestellung`, `Gespart`, `Betrag`, `Endsumme`). Whether the OCR skip list needs these words
  too is only worth asking once a photo of *this* layout exists

## Affected Tests
- `pdf_receipt_parser` suites: a fixture from the real dump, plus the existing synthetic cases which must stay green
- Whatever covers `creditCents` today, so the credit rule is not traded away for the terminator

## Fixtures Needed
No committed PDF (`decisions.md`, 2026-08-10/11). Real coordinates transcribed from `.claude/tmp/picnic_pdf_words.tsv`.

Generated, not typed: `.claude/helper/pdf_dump_to_fixture.py` emits
`test/features/drilldown/scan/data/picnic_pdf_fixture.dart` — all 1188 words over 5 pages, held as a raw-string table plus a
parser rather than as `ReceiptWord` literals, because `dart format` spreads each literal over nine lines and a thousand of them
would bury the suite.

## Deviation from this ticket's wording — undelivered rows are found positionally

The ticket describes "the `Hoppla` detection" while an AC forbids a growing skip vocabulary, on 055's evidence that a
misspelled label defeats a word list. Both are satisfied without the word: **below the terminator, a row carrying an amount
that is neither a total, nor a credit, nor already in the parser's skip list is an undelivered article.** On this document that
is exactly the 3,90 € row.

Nothing sender-specific was added. The cost is that another kind of late row — a tip, a delivery fee printed after the subtotal
— would also count as undelivered and raise the expected sum; that surfaces as a mismatch rather than as a silently dropped
position, and no real document has shown the shape. Recorded in ADR 0157.
