# Split a Picnic PDF at its `Hinzugefügt am` sections

| Field | Value |
|-------|-------|
| **Type** | Feature |
| **Epic** | Drilldown |
| **Domain** | Drilldown |
| **Blocked By** | 061 |
| **Status** | Ready |

## Description
A Picnic order can be added to after it was placed, and each part is charged separately — so one document describes several
bookings. Ticket 057 dropped section parsing on 2026-08-25, but for a **photo**: the receipt is far too long for one
screenshot, so the user crops per day instead. That reasoning does not apply to the PDF, which arrives whole and whose text
layer is readable in the test VM (`decisions.md`, 2026-08-17). Sections are therefore parseable here, and 057 stays as it is —
its subject is the booking as a plausibility bound, which is PDF-independent and still needed (see below).

Wanted: a scan of such a PDF offers the rows of **one** section — the one belonging to the booking it is attached to — instead
of every row of the whole delivery.

## What the dump says
`test/tool/receipt_pdf_dump_test.dart` over a real 5-page document, 2026-09-08, coordinates in
`.claude/tmp/picnic_pdf_words.tsv` (gitignored; page numbers below are 1-based, the TSV's `page` column is 0-based).

**The heading is real and geometrically distinguishable.** `Hinzugefügt am <Wochentag> <d> <Monat>` at `x 175.1`, word height
**12.0** against a median word height of **8.0**. Twice in the document: page 1 `top 381.0` and page 4 `top 387.0`. It is a
heading, **not** a column — the reading that motivated this ticket was mistaken about that, which the dump settles.

**The key is the order number, not the date.** Both headings read `Hinzugefügt am Sonntag 6 September` — the *same* date. One
line below each sits `Bestellnr` with a different value: `803-708-1345` and `904-498-1574`. Splitting on the date would merge
the two sections. So the date is unusable as a key inside the document, before the PayPal shift against the booking date even
enters the picture.

**No subtotal is printed per section.** The document carries exactly one `Zwischensumme` (128,79 €, page 4) and one
`Gesamtbetrag` (120,91 €, page 5), both at the end. A section's subtotal has to be **summed from its rows**, and can be
compared against nothing printed.

**Deposits and taxes are global.** `Pfand` / `Flaschen` / `Tüten`, `Eingereichtes Pfand` and `Mwst 7% / 19%` all sit behind the
last section. Nothing is allocated per section, so a computed section subtotal can never exactly equal a booking amount that
carries its share of the deposit. **The subtotal is a hint, not a checksum** — which is why 057's rule stands: the booking
stays the only external figure, and 019's Restposten closes the rest.

**The section sizes are lopsided.** Counting the quantity column (`x ≈ 148.9`): 48 rows in the document, of which the second
section holds **exactly one** (page 4, `top 451.5`, 2 units). The rest belong to the first section, plus the undelivered row
at `top 738.0` that 061 removes.

## Open questions, to be settled during refinement

### Settled: a section without a heading
Both sections of this document carry `Hinzugefügt am`, so an un-added original order has never been
dumped and we cannot say whether it appears as an unlabelled first block. Rather than wait for a
second document, the split rule is written so that both readings produce the right answer:

> A `Hinzugefügt am` heading **opens** a section. Rows that precede the first heading form a section
> of their own, with no heading and no `Bestellnr`.

If the original order is always covered by a heading, that leading section is simply empty and the
rule reduces to "one section per heading" — the observed document. If an un-added original order
ever does arrive unlabelled, its rows are already a section instead of being silently attached to
the first *added* order, which would be the damaging failure. No layout is assumed either way, so
this does not repeat 045's mistake of fixing against an imagined document.

Consequence for the UI: a headingless section cannot be labelled with a `Bestellnr`, so the choice
mechanism needs a fallback label.

### Settled: the user picks the section
A picker, not an automatic match. Each section is offered with its `Bestellnr`, its row count and
its summed subtotal; one tap selects it and the review opens with that section's rows.

The automatic match was rejected on the dump's own evidence: the deposit and the taxes are global
and unallocated, so **no** section's summed subtotal can equal the booking it belongs to. An
auto-match would therefore be ranking sections by a delta that is noise, and the lopsided sizes (47
rows against one) mean it usually lands correctly by magnitude rather than by arithmetic — right for
the wrong reason, and silent when wrong. A hybrid was rejected too: the "clearly closest" threshold
it needs is not derivable from anything printed, and it makes the rare path the untested one.

Labels, German UI:

| Element | Text |
|---------|------|
| Title | `Welcher Teil der Lieferung?` |
| Section with a heading | `Bestellnr` verbatim, e.g. `803-708-1345` |
| Headingless leading section | `Ursprüngliche Bestellung` |
| Per section, second line | row count + `Zwischensumme <amount>` |

One section in the document means no picker — the review opens directly, which keeps every
single-section receipt exactly as it is today.
### Settled: `Bestellnr` is not persisted
It stays a parse-time label — it feeds the picker and is dropped with the document bytes. No Isar
field, no `make gen`, no migration, and no Picnic-specific term inside a sender-neutral entity.

What this leaves in place, verified against the code rather than assumed: the scan flow already
collects `documentMatches` — "earlier imports of this exact photo, newest first (ticket 009)" —
exposed as `documentSeenBefore`
(`lib/features/drilldown/scan/domain/receipt_scan_flow_controller.dart:78,117`) and read at
`lib/features/drilldown/scan/presentation/receipt_scan_flow.dart:61`. Scanning the same PDF a second
time, for the second part of the delivery, is now an **intended** flow, so that signal will fire
every time it is used as designed.

It is informational today and must stay that way. 062 adds no block of its own, and storing
`Bestellnr` would not have helped here — it would only have made the warning more precise about
something the user is doing deliberately. If the repeated warning turns out to be noise in practice,
that is a 009 follow-up, not part of this ticket.

## Acceptance Criteria
- [ ] A section boundary is recognised from the `Hinzugefügt am` heading plus its `Bestellnr` line, by geometry and not by a
      sender vocabulary — heading height against the document's median is the signal, in the spirit of `decisions.md`
      (2026-08-21)
- [ ] The date is **not** used to distinguish sections, and a test pins the real case of two sections sharing one date
- [ ] Each section reports its own summed subtotal, and no mismatch banner is raised against it — it is not a printed total
      (057)
- [ ] A document without any heading behaves exactly as today: one section, nothing changes
- [ ] Rows that precede the first `Hinzugefügt am` heading form their own section, with no
      `Bestellnr` — the rule holds whether or not an un-added original order is ever printed
      unlabelled, and no document is assumed to prove it
- [ ] Two or more sections open a picker titled `Welcher Teil der Lieferung?`, each entry showing
      its `Bestellnr` (or `Ursprüngliche Bestellung` for the headingless one), its row count and its
      summed `Zwischensumme`; one tap opens the review with that section's rows only
- [ ] A single-section document shows no picker and reaches the review exactly as today
- [ ] No automatic section-to-booking match on subtotal, in any form — the global deposit makes the
      delta meaningless, and a test pins that the one-row section is not chosen by arithmetic
- [ ] `Bestellnr` is a label only; no Isar field is added and `make gen` is not needed
- [ ] Re-scanning the same PDF for a second section stays possible: `documentSeenBefore` (009) may
      warn but must not block, and 062 introduces no block of its own
- [ ] Global blocks (deposit, taxes, `Zwischensumme`, `Gesamtbetrag`) belong to no section — 061 already keeps them out of the
      positions, this ticket must not reintroduce them as members of the last one
- [ ] The fixture is generated from the real dump's coordinates, and pins two sections with one shared date, their row counts
      (one of them a single row) and their subtotals
- [ ] `make check` green

## Out of Scope
- Everything 061 owns: the `Zwischensumme` terminator, the undelivered rows, the deposit
- Splitting a **photo** into sections — 057's reframe stands, a screenshot cannot hold the document
- Matching a section to a booking by date; the dump shows the date does not distinguish them

## Affected Tests
- `pdf_receipt_parser` suites for the section split, on the real dump's coordinates: two sections
  sharing one date, the 47/1 row split, a leading headingless section, and the global blocks
  belonging to none of them
- The scan flow for the picker: two sections offer a choice, one section offers none

## Fixtures Needed
No committed PDF (`decisions.md`, 2026-08-10/11). Real coordinates transcribed from `.claude/tmp/picnic_pdf_words.tsv`.
