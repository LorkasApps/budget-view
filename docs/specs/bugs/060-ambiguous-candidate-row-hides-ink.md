# An ambiguous candidate row trips a framework assertion

| Field | Value |
|-------|-------|
| **Type** | Bug |
| **Epic** | Drilldown |
| **Domain** | Drilldown |
| **Blocked By** | None |
| **Severity** | Low |
| **Status** | Done |

## Description
Opening the scan review with at least one ambiguous candidate throws a framework
assertion, once per such row:

```
ListTile background color or ink splashes may be invisible.
The ListTile is wrapped in a ColoredBox that has a background color. Because
ListTile paints its background and ink splashes on the nearest Material ancestor,
this ColoredBox will hide those effects.
```

Debug-only, and nothing crashes. The visible cost is that the highlighted row
swallows its own tap feedback. The real cost is noise: ten identical exceptions
scroll past in the console of the one screen where OCR problems get diagnosed, and
they can bury the exception that matters. Found while collecting the `OcrResult`
dump for ticket 055 — on that screen, at that moment, exactly the wrong place for
console noise.

## Repro Steps
1. Debug build (`make run`)
2. Open a saved booking → positions section → scan a receipt whose OCR yields at
   least one row without a description (`LineItemParseState.ambiguous`)
3. The review screen (`Erkannte Positionen`) appears — the assertion fires once per
   ambiguous row

## Expected vs Actual
- **Expected:** the row is tinted and still shows its ink splash on tap; no assertion.
- **Actual:** the assertion fires per row, and the splash is painted where nobody sees it.

## Affected Envs
`dev` (debug builds). Assertions are stripped from release, so `prod` shows the
swallowed splash but no error.

## Workaround
None needed — the screen works.

## Since When
2026-08-17, commit `3223455` (ticket 018) — the commit that first wrote
`_CandidateRow`. `git log -S'tertiaryContainer'` on `scan_review_screen.dart`
returns that one commit and nothing since, so the tinted `Container` is original
to the row and no later change introduced it. The assertion only started being
read when ticket 055 put a person in front of that console.

Not a regression, which is why severity stays Low: the screen has shipped this
way since V1.

## Cause
`_CandidateRow` (`lib/features/drilldown/scan/presentation/scan_review_screen.dart`,
lines 291-293):

```dart
return Container(
  color: ambiguous ? theme.colorScheme.tertiaryContainer : null,
  child: ListTile(...),
);
```

A `Container` with a colour and no other decoration compiles to a `ColoredBox`,
which sits between the `ListTile` and the `Material` it paints its ink on.

## Fix
Confirmed during refinement. `ListTile` already owns this: `tileColor` paints
through the Material ancestor instead of over it. Dropping the `Container` and
moving the colour onto the tile removes both the assertion and one widget from
the tree:

```dart
return ListTile(
  tileColor: ambiguous ? theme.colorScheme.tertiaryContainer : null,
  ...
);
```

The alternative the framework message suggests — wrapping the tile in its own
`Material` — adds a widget to keep a `Container` that was never needed.

## Acceptance Criteria
- [x] `_CandidateRow` returns a `ListTile` with no `Container` wrapper
- [x] An ambiguous row's `ListTile.tileColor` is `theme.colorScheme.tertiaryContainer`
- [x] A non-ambiguous row's `ListTile.tileColor` is `null`
- [x] Rendering a review with at least one ambiguous row raises no framework
      assertion — `testWidgets` fails on a reported `FlutterError`, so this is
      covered by the test above existing at all, not by a separate check
- [x] `make check` green — 708 passed, 6 skipped (the `TR_PDF` dump harness,
      which skips without the env var)

The ink splash is **not** an AC here. A splash is painted, not a widget property,
so no widget test can see it; and once the fill moves to `tileColor` the splash
and the fill share one `Material`, which is the whole point of the fix. The visual
confirmation is one line on 036, which already blocks on this ticket:
`an ambiguous row inks on tap`. 060 reaches `Done` on `make check` alone.

## Affected Tests
`test/features/drilldown/scan/presentation/scan_review_screen_test.dart`.

The gap that let this through: no widget test renders a `_CandidateRow` whose
`parseState` is `ambiguous`, or the assertion would have failed the suite rather
than waiting for a device. A test that renders one is the actual regression guard
here — more valuable than the fix.

New group, following the file's `group('<thing> (ticket NNN)')` convention:

```dart
group('an ambiguous row (ticket 060)', () {
  testWidgets('is tinted through tileColor, not a Container', ...);
  testWidgets('leaves a read row untinted', ...);
});
```

Find the tile with `find.byType(ListTile)` and read `tileColor` off the widget;
asserting on `find.byType(Container)` would be brittle, since the surrounding
layout is free to use one.

## Fixtures Needed
No. One ambiguous candidate built inline.
