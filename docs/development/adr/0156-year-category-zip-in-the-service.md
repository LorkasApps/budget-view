---
title: "The year's netted category breakdown is zipped in the report service, not in the table"
date: 2026-10-06
tags:
  - adr
description: The two directional span reports are combined into one netted breakdown by a service method, following computeResultSeries, so netting and row order are covered by domain tests rather than widget tests.
---

# 0156 — The year's netted category breakdown is zipped in the report service, not in the table

**Status:** Accepted, 2026-10-06

## Context

Ticket 065 gives year mode a `Kategorien` breakdown whose `Ergebnis` nets income against expenses
per category. Direction is decided on a booking's sign, so the two halves live in two separate
reports and have to be combined somewhere.

The ticket's own wording put that somewhere in the view: "the year table calls it twice, once per
direction, and zips the two by `categoryUuid`". The code had already answered the same question the
other way for the month series — `computeResultSeries` runs `computeSeries` once per direction and
zips inside the service, precisely so the figures cannot contradict the rows beneath them.

Zipping in the widget would have put the netting, the union of categories across directions and the
sort by magnitude behind a widget test, where arithmetic is expensive to assert and easy to get
wrong at the edges (a category present in only one direction, an `Ohne Kategorie` row that has to
sort in like any other).

## Decision

The zip lives in the service. `computeSpan` rolls one direction of a span up into a
`MonthlyCategoryReport`; `computeCategoryResult` calls it once per direction, unions the categories,
nets them into `CategoryResultRow`s, appends the uncategorized row and sorts by
`netCents.abs()` descending. The view receives a finished, ordered `YearCategoryReport`.

The span load is shared with `computeSeries` through a private `_load`, so ADR 0084 still holds:
one service owns resolver, rollup, direction and uncategorized handling, and the rollup arithmetic
exists in exactly one place. Folding the twelve monthly trees was rejected for the same reason — it
would re-derive `rollupCents` per node a second time.

## Consequences

Netting, the cross-direction union and the row order are domain-testable without pumping a widget,
which is what `year_category_report_service_test.dart` does. The view keeps no arithmetic: it reads
`netCents` and renders it.

The price is one extra pass over bookings, positions and the category tree per recomputation, the
same price ticket 052 already accepted for `computeResultSeries` on a local single-user database.

`CategoryResultRow` carries no icon, colour or depth. The year breakdown is a table without a
donut, so those fields would never be read.

## Evidence

- `lib/features/analytics/domain/monthly_category_report_service.dart:101` — `computeSpan`, one
  direction of a span as a single report
- `lib/features/analytics/domain/monthly_category_report_service.dart:130` —
  `computeCategoryResult`, the zip, the uncategorized row and the sort
- `lib/features/analytics/domain/monthly_category_report_service.dart:190` — `_load`, the span load
  shared with `computeSeries`
- `lib/features/analytics/domain/monthly_category_report_service.dart:270` —
  `computeResultSeries`, the precedent this follows
- `lib/features/analytics/domain/year_category_report.dart:6` — `CategoryResultRow`, where the sign
  is made
- `lib/features/analytics/presentation/result_view.dart:201` — `YearCategoryView`, which renders
  the finished order
