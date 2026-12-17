# V2 verification checklist: receipts, PDF invoices, tagging suggestions

| Field | Value |
|-------|-------|
| **Type** | TechDebt |
| **Epic** | None |
| **Domain** | Drilldown |
| **Blocked By** | 034, 035, 033, 037, 060, 061, 062 |
| **Severity** | Medium |
| **Effort** | L |
| **Status** | Ready |

## Description
Split out of ticket 028. The receipt area failed hard enough during the milestone-1 pass that walking the rest of its
checks would have measured a broken pipeline: prices pair with the wrong items on the slightest skew and the totals and
payment block arrive as positions (035), and the release build cannot recognise anything at all (034). Every remaining
check would have inherited those defects instead of testing its own subject.

So the receipt checks live here and run **after** their fixes land. The ticket also carries the human checks for PDF
receipts (033), which cannot be automated for the same structural reason: no test VM binding for the native halves, and
no test can judge whether a parsed invoice actually matches the paper.

Same rules as 028: this ticket produces findings, not code. Every deviation becomes its own Bug ticket referencing this
one, observations are noted inline behind the check, and `Done` means the pass happened — not that the app is clean.

### Scope boundary against 060, 061 and 062
Those three were refined before this ticket, so the cut is drawn explicitly:

| Ticket | Owns | 036 owns |
|--------|------|----------|
| 060 | The `tileColor` fix and the widget test asserting it | The painted ink splash, which no widget test can see |
| 061 | The `Zwischensumme` terminator, the undelivered row, the single 4,89 € deposit, the 125,20 € arithmetic — all pinned by a generated fixture | Nothing. A device adds no signal a fixture does not already give |
| 062 | The section split, the picker's behaviour, the label rule — unit- and widget-tested | The picker on a real screen: tap targets, label overflow, and that the one-row section really opens with one row |

The rule this sets for future blockers: 036 takes a check only when the test VM structurally cannot
run it. Anything a fixture or a widget test can pin stays with the ticket that introduced it, which
is why the blocker list stops growing here.

## Risk if ignored
The scan pipeline is the only place in the app where data is *derived* rather than entered or imported, so it is the only
place that can be confidently wrong. Ticket 022 (price trends) reads exactly this data, and 023 will build on it.

## Verification Strategy
Physical Android device. Run each area **once on a release APK and once on debug** — 034 exists because those two
disagreed, and nothing in the automated suites can tell them apart. Have at least three receipts from different shops,
and at least two PDF invoices from different senders.

## Acceptance Criteria

### Receipt scan, re-run after 034 and 035 (016, 017, 018)
- [ ] Release APK recognises text at all — the exact failure of 034, re-checked on a shipped artifact rather than on
      `make run`
- [ ] OCR umlauts: a real receipt round-trips `Käse`, `Öl`, `Süß`, `Brühe` in the review screen
- [ ] Rotation: a portrait capture is recognized as well as a landscape one — ML Kit reading EXIF through
      `InputImage.fromFilePath` is the assumption behind the temp-file detour
- [ ] Heuristic accuracy on ≥ 3 receipts from different shops: note how many rows land `ok` / `ambiguous` / `unparsed`,
      and whether two receipt rows were ever merged into one candidate
- [ ] Prices land on the right rows, including on a deliberately skewed photo (035's first half)
- [ ] No address, totals, `Bargeld`, `Rückgeld` or EC terminal row becomes a position (035's second half)
- [ ] Review screen: toggles, row edit, `Zeile hinzufügen`, `alle kategorisieren` behave on a real list
- [ ] Confirm persists with the right sign and the Restposten closes the gap
- [ ] Re-scanning the same photo triggers the doc-hash warning, and proceeding notes `Erneuter Scan trotz Warnung`
- [ ] `Weiteren Bon scannen` runs a second pass on the same booking
- [ ] Cache directory holds no `scan_*.jpg` leftovers after several passes (the `finally` delete fires on device)

### Item grouping, moved from 028 (022)
- [ ] Grouping against real OCR data: how many spelling variants of one product became separate groups. That number
      decides whether the item-merge tool sketched in 022 is worth a ticket — and it only means something once 035 is
      fixed, because shifted prices and noise rows distort the very grouping it measures

### PDF receipts (033)
- [ ] The source picker offers the PDF path, and `file_selector` returns a real invoice
- [ ] A digital invoice parses **without** OCR — recognition must not be involved at all for a PDF carrying a text layer
- [ ] Positions match the paper: descriptions, prices, and quantity / unit price where the invoice prints them
- [ ] Umlauts survive text extraction (a different code path from OCR: Syncfusion, not ML Kit)
- [ ] An invoice from a **second** sender is either parsed or refused with a readable message — never silently
      half-parsed, same bar as the statement import
- [ ] A scanned PDF **without** a text layer behaves as 033 decided (refuse with a message, or fall back) — and whatever
      it does, it says so
- [ ] Multi-page invoice: whatever 033 decided about pages holds, and nothing is silently dropped
- [ ] The invoice attaches to the intended booking, and the Restposten closes the remaining gap
- [ ] Confirm writes one `ImportedSource` row whose kind and label read correctly in the import history — the enum
      question of 033 becomes visible exactly here
- [ ] Re-picking the same PDF triggers the doc-hash warning with wording that fits a receipt, not a bank statement
- [ ] Checksum behaviour as **061** defines it, not as 035 left it: an invoice carrying a `Hoppla`
      block validates against `Gesamtbetrag + undelivered + credits`, one without it against
      `Gesamtbetrag + credits` (033). A misparsed invoice is flagged rather than accepted, and a
      per-section sum is never used as the checksum — 062 settled that the global deposit makes it a
      hint only

### What only a device can see (060, 062)
Both blockers are otherwise pinned offline, so this section holds exactly the part a test VM cannot
observe — a painted ink effect and a real tap target. 061 contributes nothing here: it is validated
by a fixture generated from the real dump, and a device would tell us less than `make check` does.

- [ ] An ambiguous candidate row is tinted **and** shows an ink splash when tapped — the half of
      060's AC 1 that no widget test can assert, since a splash is painted rather than a property
- [ ] A Picnic PDF with two sections opens `Welcher Teil der Lieferung?` listing both `Bestellnr`
      values with their row count and summed `Zwischensumme`
- [ ] Neither picker label overflows on a real screen — the suggestion-marker row already overflowed
      once (`errors.md`), and a `Bestellnr` plus an amount is a wider line than that was
- [ ] Picking the one-row section opens the review with that single row, not with all 47
- [ ] A single-section PDF shows no picker at all and reaches the review directly
- [ ] A headingless leading section, if one ever appears, is labelled `Ursprüngliche Bestellung` —
      note it as a finding either way, since no dumped document has shown one

### Category suggestions, moved from 028 (014)
Held back because these checks measure how well the loop *learns*, and the correction path of 037 changes what a user
does when it guesses wrong. The photo half of the import history sits here too: it needs a confirmed scan, which 035
currently makes untrustworthy.

- [ ] `Alternativen` opens the sheet with at most 3 entries and their counts; picking one replaces the category and drops
      the marker
- [ ] Picking a category by hand drops the marker too
- [ ] Import preview: suggested rows show the marker + count next to the chip without overflowing — that row already
      overflowed once (errors.md)
- [ ] Tapping the marker opens the alternatives while tapping the chip still opens the full tree
- [ ] Learn loop on real statements: accepting a suggestion must not raise its count, overriding must raise the new
      category's count until it wins — the rule list of 025 shows `hitCount`, so this is observable
- [ ] A rule whose category was archived produces no suggestion
- [ ] Import history renders a `photo` row correctly (kind label instead of a filename), which needs one confirmed scan

## Affected Tests
None — this ticket adds no automated test. Findings may add them through their own Bug tickets. Note that PDF parsing,
unlike OCR, *is* unit-testable, so a finding here should usually become a test rather than another manual check.

## Fixtures Needed
No — real receipts and real invoices, both kept out of git.
