# Weight-based unit-price normalization for price trends

| Field | Value |
|-------|-------|
| **Type** | Feature |
| **Epic** | Analytics |
| **Domain** | Analytics |
| **Blocked By** | 015, 018, 022 |
| **Status** | Ready |

## Description
Items sold by weight — steak, cheese, loose fruit — cost a different total on every purchase because
the weight differs, not because the price moved. 022's trend therefore draws a volatile line over a
price per kilo that may have been flat all along. This ticket gives a line item a unit of measure and
lets the trend compute on the normalized unit price, €/kg, €/l or €/Stk.

Worked example: 320 g of beef fillet for 13,44 € and 450 g for 18,90 € are both 42,00 €/kg. Without
normalization the chart climbs from 13,44 to 18,90; with it, the line is flat, which is the truth.

The ticket was parked behind a precondition: 022 had to show in real use that weight actually drives
the volatility, otherwise it was to be dropped. Confirmed on 2026-12-17 — the trend of a
weight-priced article visibly jumps while its price per kilo stands still. The precondition is spent
and this ticket is live.

## Open questions, to be settled during refinement

### Settled: mass and volume, no `pack`
`MeasurementUnit` carries `g`, `kg`, `ml`, `l` and `stk`, normalizing to kg for mass, l for volume
and stk for counted goods.

Volume comes along for free — `ml`→`l` is the same arithmetic as `g`→`kg` and the same reference
mechanism, so leaving it out would only buy a second enum change and a second `make gen` the first
time a bottle of oil shows up. `pack` is dropped and counted as `stk`: "6er Pack" is not a unit but a
count of sub-items, and normalizing it needs the pack size, which is a separate parsing problem. As
an enum member it would offer the user a choice that computes nothing.

### Settled: the OCR half splits off to 068
This ticket covers the field, the reference conversion, the trend and the chart, all over units
maintained by hand in the line-item edit sheet. Recognising weight and volume from a receipt becomes
068, blocked by 023 and additionally blocked until a real receipt with a weight line has been dumped.

The shapes sketched in the original ticket — `320g`, `1,5 kg`, `0,5 l`, `500 ml` — are assumptions,
and no dump supports them. Writing patterns against an imagined receipt is precisely how 045 failed
and what 062 refused to repeat. Nothing else here depends on that evidence: `quantity` is already
user-editable, so the normalization path is fully reachable and fully testable without any OCR work,
and 068 lands on a feature that already works rather than being its entry condition.

### Settled: a mixed-dimension group falls back to the total price
A group holding both mass and counted rows computes on the total price, exactly as 022 does today,
and the chart states why.

Choosing a reference unit per group, as the original ticket sketched, cannot resolve the conflict it
was meant to resolve: `stk` does not convert into `kg` in either direction, so there is no reference
that makes the group coherent. It also demands a decision in the middle of reading a chart, usually
over one or two mis-entered rows, which turns a read-only screen into a chore. Splitting the group
into two lines was rejected because two Y-axis units in one diagram is hard to read for what is
almost always a data-entry slip. The row stays correctable in the edit sheet, which is where a
data-entry slip belongs.

Note that "formerly g, now kg" is not this case at all — both are mass and both convert to kg. Only a
dimension break triggers the fallback.

### Settled: a line item without a unit keeps `null`
Existing line items are not migrated to a default. `unit` is nullable and `null` means not recorded,
as "not set" does everywhere else in this app, and a group containing `null` rows takes the same
total-price fallback as a mixed-dimension group.

Defaulting old rows to `stk` was rejected because it does not preserve the stock, it invents it: a
320 g steak becomes one piece at 13,44 € and enters the trend as a point that is wrong rather than
missing, which is worse than absent and only visible to someone reading a legend. Hiding unitless
rows was rejected because immediately after the release they are nearly all of the data, so the chart
would look empty while the data sits right there.

Both fallbacks — dimension break and missing unit — are the same path and are built once.

## Acceptance Criteria

### Model
- [ ] `MeasurementUnit` exists with `g`, `kg`, `ml`, `l`, `stk`; no `pack` member
- [ ] `LineItem.unit` is nullable and existing rows keep `null` — no migration writes a default
- [ ] The domain type is `MeasurementUnit?`; if Isar cannot carry a nullable enum directly it is
      persisted as a nullable index and mapped at the boundary, so the domain never sees a sentinel
- [ ] `make gen` has been run and the regenerated `*.g.dart` is committed

### Editing
- [ ] The line-item edit sheet shows a unit picker whenever `quantity` is set
- [ ] The picker offers clearing the unit back to `null`, since a wrongly set unit must be undoable
- [ ] Changing a unit recomputes the group's trend without a restart

### Normalization
- [ ] The trend computes the unit price per line item, normalized to kg for mass, l for volume and
      stk for counted goods
- [ ] A group whose rows are all mass computes in €/kg even when the rows were entered in `g`, and a
      test pins that `g` and `kg` in one group are not treated as a conflict
- [ ] A group mixing dimensions — mass with `stk` — computes on the total price instead
- [ ] A group containing any `null` unit computes on the total price instead
- [ ] Both fallbacks go through one code path, and a test pins that they do

### Chart
- [ ] The Y-axis label follows the reference unit: `€/kg`, `€/l` or `€/Stk`
- [ ] A fallen-back group labels its Y axis with the total price and carries the note
      `Einheiten uneinheitlich oder fehlend` — in the chart itself, not behind an info icon
- [ ] No dialog is raised for either fallback

### Compatibility
- [ ] 022's behaviour is unchanged for any group this ticket does not normalize
- [ ] Nothing in this ticket parses a receipt; no weight or volume pattern is added anywhere

### Gate
- [ ] `make check` green

## Out of Scope
- Recognising weight and volume from a receipt — that is 068, and it waits for a real dump
- Pack sizes and anything derived from them
- The item-merge tool sketched in 022
- Changing how 022 groups items; the normalized description stays the grouping key

## Affected Tests
- The normalization service over generated line items: a pure-mass group entered in mixed `g`/`kg`,
  a mass-plus-`stk` group, a group with `null` units, and a clean `l` group
- A round-trip of `LineItem` pinning that `unit` survives as `null` and is never defaulted
- The chart's label and note, as a widget test — the fallback note is the part a user actually reads
- No test may depend on OCR output; the unit arrives through the edit path only

## Fixtures Needed
No new generator. 022's existing trend fixture gains an optional unit per generated line item, with
`null` as the default, so one generator keeps serving one entity — the same argument that rejected a
separate fixture set in 066.

The side benefit is that 022's own suite, left on the default, becomes the proof that unitless rows
behave exactly as before. The cost is a change to a fixture 022 depends on, so 022's tests have to be
green before and after without being edited.

Nothing real is committed: no receipt, no dumped coordinates. Those belong to 068.
