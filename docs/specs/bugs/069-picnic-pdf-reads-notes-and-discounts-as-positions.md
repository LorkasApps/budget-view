# A Picnic PDF reads price-tag notes and discounts as positions

| Field | Value |
|-------|-------|
| **Type** | Bug |
| **Epic** | Drilldown |
| **Domain** | Drilldown |
| **Blocked By** | 061 |
| **Severity** | Medium |
| **Status** | Draft |

## Description
Split out of 061 on 2026-12-17. 061 closed the item list at `Zwischensumme` and fixed the checksum, and
the same document still reads **14,15 € too much**: 40 positions summing 139,35 € against an expected
125,20 €.

The remaining gap is a different class of defect. 061 was about *which region* of the invoice is the
basket; this is about *which rows inside that region* are articles at all, and about blocks the
clustering splits in the wrong place.

## What the reading shows
Measured on the generated fixture (`test/features/drilldown/scan/data/picnic_pdf_fixture.dart`, the
same dump 061 used), via a throwaway diagnostic that wrote the 40 rows out:

| Row | Amount | What it actually is |
|-----|--------|---------------------|
| `jetzt 2.49€` | 2,49 € | A price-tag note promoted to its own position. The same note is glued to its article correctly two rows later: `Steinhaus Gyoza Gemüse 168g jetzt 2.49€` |
| `Bündel-Bonus` | 10,36 € | A **discount**, counted as a purchase. Elsewhere the same label is glued into an article instead: `Tyskie Pils 6 x 500ml Bündel-Bonus` |
| `IGP 250ml` | 2,79 € | A description with its article name missing — `Weingenuss Chardonnay IGT 750ml` exists separately, so this is some other row's remainder |
| `Art 10% 1kg` | 2,29 € | Same shape; `Gyros-Art 500g` reads separately |

The first two account for 12,85 € of the 14,15 €. The remaining **1,30 € is unattributed** — it was
not chased further, because guessing at it without the geometry would be inventing a cause.

## Two questions this raises
- **Is a discount a negative position or not a position?** A `Bündel-Bonus` reduces what was paid,
  which is what `receiptCreditPrefixes` already models — but a `LineItem` amount is an unsigned
  magnitude whose sign belongs to the booking (015), so a discount cannot simply be a position with a
  minus. It may belong with the credits, which would also make the expected sum come out right
- **Why does the same label glue in one place and split in another?** Both `Bündel-Bonus` and
  `jetzt 2.49€` appear glued to an article in one row and standing alone in another, which points at
  the block-clustering tolerance rather than at vocabulary — the honest fix is geometric

## Open questions for refinement
- Whether a discount joins `receiptCreditPrefixes`, gets its own concept, or stays out of scope
- Whether the split blocks are a tolerance problem or a column problem, which the dump can answer
- Whether the unattributed 1,30 € is a third defect or a consequence of the first two
- Whether any of this is worth sender-independent treatment at all, or whether it only ever shows up
  on this layout

## Acceptance Criteria
_Not refined yet._

## Out of Scope
- Everything 061 owns: the `Zwischensumme` terminator, the undelivered rows, the checksum rule, the
  charged deposit
- Section splitting — that is 062

## Affected Tests
- `pdf_receipt_parser_test.dart`, specifically the group `a real Picnic invoice (ticket 061)`. Its
  test `still reads 14,15 € too much, for reasons ticket 069 owns` pins the current wrong figures on
  purpose, so closing this ticket **must** rewrite that expectation — if it still passes, nothing was
  fixed

## Fixtures Needed
No. 061's generated fixture is the document; this ticket adds no new material.
