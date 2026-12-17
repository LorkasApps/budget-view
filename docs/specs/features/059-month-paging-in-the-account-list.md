# Month paging in the account's booking list

| Field | Value |
|-------|-------|
| **Type** | Feature |
| **Epic** | None |
| **Domain** | Transaction |
| **Blocked By** | None |
| **Status** | Ready |

## Description
The booking list shows every booking an account ever had. This ticket reduces it to one month at a
time, stepped through the way the report is.

Besides being easier to read, it is the honest answer to a scale question 053 accepted as a cost:
053 filters in memory over everything the account's stream delivers. A month is the natural boundary
at which that stream could later load one month instead of all of them, turning "grows with the
history" into "constant". That loading change is still not this ticket.

## Settled before refinement (user, 2026-08-25)
The month is **not a filter**, it is paging: the screen always shows exactly one month and steps
through them like the report. There is no "all bookings" view any more, so the month cannot be
cleared and 053's reset action must not touch it. The default is the current month.

## Open questions, to be settled during refinement

### Settled by time: 053 shipped, so this extends it
The original ticket asked whether this blocks on 053 or is folded into it. 053 is `Done`, so the
question is moot: 059 extends the control row that shipped rather than designing a second one. The
concern behind the question stands — the row must read as one filter surface, not as three controls
that do not know about each other — and it survives as an acceptance criterion.

### Settled: arrows for the step, the month label for the jump
Two arrows move one month; tapping the month label opens the picker the report already uses.

Since the month is paging rather than a filter, stepping is the primary movement and deserves to be
one tap with no dialog. But with several years of history, "December last year" is fourteen taps
away, and that is exactly where old bookings are looked for, so a jump has to exist. Putting the jump
on the label keeps the `DatePicker` compromise from `decisions.md` (2026-08-20) — swallowing the
irrelevant day — on the rare path instead of making it the only path. Arrows alone and picker alone
were both rejected for being one half of this.

### Settled: the header shows the balance as of the end of the shown month
Not the all-time balance, and not a month total.

This is the only figure that is true about what is on screen, and it costs almost nothing: in the
current month it equals today's balance, so the default view does not change at all, and 053 already
holds the full stream in memory, so no new query is needed. Leaving the all-time balance was rejected
because a month of rows under an all-time figure reads as the month's balance, and after this ticket
that misreading is permanent rather than occasional. A month total as a second line was rejected
because 053 already refused a filtered sum in the header, and two figures stacked invite exactly the
confusion this is meant to remove.

What it does introduce is a third meaning of "balance" in the code, and accounts carrying an
`openingBalance` need care so the historical figure starts from it rather than from zero.

### Settled: search suspends the paging, the category filter does not
While there is text in the search field the list shows matches across the whole history, each row
carrying its date, and the arrows rest. Clearing the field returns to the month. The category filter
stays a refinement inside the current month.

The settled rule above removed the all-time view, but searching for a booking whose date is unknown
is the case search exists for — the two collide, and search has to win, because a search confined to
a month cannot answer the question it is asked. Search is therefore a mode, not a filter on the page.
The category filter is the opposite: it refines browsing, and letting it suspend the paging too would
hand back the long list this ticket exists to remove.

### Settled: the month resets on entry, survives navigation
Opening a booking and coming back keeps the month. Entering the account afresh starts at the current
month again.

This separates "I am still working here" from "I am looking in anew". Persisting it like the report's
filters was rejected because the account list is an account's default view rather than a deliberate
analysis: a month-old position would greet the user with what looks like missing data. Keeping it
only until the app restarts was rejected because Android decides when that happens, so the behaviour
would be unpredictable for reasons the user cannot see.

### Settled: stepping is bounded by the data, and the arrows show it
Back to the account's oldest booking month, forward to the current month. Empty months in between
show an empty state naming the month. At a bound the arrow is disabled rather than hidden.

The forward bound needs no judgement: `bookingDate` is validated as not future
(`docs/development/reference/transaction.md`), so no booking can exist beyond the current month and
nothing becomes unreachable. Unbounded stepping was rejected because wandering into empty years gives
no signal that the end was passed; bounding only backwards was rejected for leaving that same void in
the direction a mis-tap lands in. The disabled arrows carry a free side benefit — they show how far
the history reaches.

## Acceptance Criteria

### Paging
- [ ] The list shows exactly one calendar month, defaulting to the current month
- [ ] There is no way to clear the month or reach an all-bookings view, and 053's reset action leaves
      the month untouched
- [ ] Two arrows step one month back and forward
- [ ] Tapping the month label opens the same picker the report uses, and the day it returns is
      ignored
- [ ] Back is bounded by the account's oldest booking month, forward by the current month
- [ ] At a bound the arrow is visibly disabled, not hidden
- [ ] A month with no bookings shows an empty state naming that month, and stepping still works

### Header
- [ ] The header shows the account's balance as of the end of the shown month
- [ ] In the current month that figure equals the present balance, and a test pins the equality
- [ ] An account with an `openingBalance` starts its historical figure from that balance, not zero
- [ ] No month total is added to the header

### Search and category
- [ ] Non-empty search shows matches across the whole history, regardless of the selected month
- [ ] Each search-result row carries its date, since results span months
- [ ] The arrows and the month label are inert while a search is active
- [ ] Clearing the search returns to the month that was selected before
- [ ] The category filter applies within the shown month only, and combines with the month as AND
- [ ] Search combined with a category filter still spans the history

### State
- [ ] Navigating to a booking and back keeps the month
- [ ] Entering the account from elsewhere starts at the current month
- [ ] Nothing about the month is persisted across an app restart

### Control row
- [ ] Search, category and month read as one control row, not three unrelated controls — the
      concern 053 raised when both tickets were designed apart

### Gate
- [ ] `make check` green

## Out of Scope
- A date-range filter; this is one calendar month at a time
- Loading only the selected month from Isar — worth its own ticket if 053's in-memory filtering ever
  hurts, and this ticket's month boundary is what would make it possible
- Any change to the report's own month control

## Affected Tests
- The booking-list tests: the default month, stepping, both bounds with their disabled arrows, an
  empty month, and the combination with search and category
- The header's historical balance, including the current-month equality and an account with an
  `openingBalance`
- Search suspending the paging and restoring the month afterwards

## Fixtures Needed
No new material. The existing account and transaction generators are parameterized differently: one
account whose bookings span several months with a deliberately empty month in between, and a defined
oldest booking to serve as the backward bound.

That shape is what makes the new edge cases testable at all — without the gap and without a known
oldest month, neither the empty state nor the arrow disabling can be pinned.
