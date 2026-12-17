# Recognise weight and volume on a receipt line

| Field | Value |
|-------|-------|
| **Type** | Feature |
| **Epic** | Analytics |
| **Domain** | Drilldown |
| **Blocked By** | 023 |
| **Status** | Draft |

## Description
Split out of 023 on 2026-12-17. 023 gives a line item a unit of measure and normalizes the price trend
on it, but the unit has to be set by hand in the edit sheet. This ticket fills `quantity` and `unit`
from the receipt itself, so the normalization reaches purchases the user never edits — which is most
of them.

## This ticket waits for evidence, not only for 023

**No dump of a weight line exists.** The shapes 023 originally sketched — `320g`, `1,5 kg`, `0,5 l`,
`500 ml` — are assumptions about how a receipt prints a weighed article, and nothing in the repo
supports them. Receipts are also known to print the unit price themselves, often as a second line
carrying both the weight and a `EUR/kg` figure, which would change the parse entirely and might make
the computed unit price unnecessary for those rows.

Building patterns against an imagined document is how 045 failed and what 062 explicitly refused to
repeat, so this ticket does not enter refinement until a real receipt with a weighed article has been
dumped through the existing harness. The dump is the entry condition; 023 being `Done` is only the
other half of it.

## Open questions, to be settled once a dump exists
- **What does a weight line actually look like** — one line or two, which tokens, in what order, and
  is the weight on the same line as the price
- **Does the receipt print `EUR/kg` itself?** If it does, the printed figure is evidence and probably
  beats a figure computed from total and weight — and the question becomes which one wins when they
  disagree
- **Volume and counted goods:** whether a bottle prints `0,7 l` in a recognisable position at all, or
  whether volume stays a hand-set unit in practice
- **What happens on a partial read** — a weight recognised but no unit, or a unit with an unreadable
  number. 023's answer for an unset unit is `null`, and a partial read should almost certainly fall
  back to it rather than guess
- **Does a recognised unit overwrite a unit the user set by hand?** It must not, but the rule needs
  stating, because a re-scan of the same receipt is possible (009)

## Acceptance Criteria
_Not refined yet — no dump, so no layout may be assumed._

## Out of Scope
- Everything 023 owns: the enum, the nullable field, the reference conversion, the trend, the chart
  and both fallbacks
- Pack sizes
- Changing 022's grouping key

## Affected Tests
- The line-item parser against the real dump's coordinates, in the manner of ADR 0069 — layout rules
  tested against dumped positions, never against a committed receipt
- A test pinning that a hand-set unit survives a re-scan

## Fixtures Needed
Ask once the dump exists. Expected to be transcribed coordinates, as in 062 — no receipt file in git,
in keeping with the rule that no raw document is ever persisted.
