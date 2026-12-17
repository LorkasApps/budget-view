# Scheduled backup to Drive

| Field | Value |
|-------|-------|
| **Type** | Feature |
| **Epic** | None |
| **Domain** | Infra |
| **Blocked By** | 066 |
| **Status** | Draft |

## Description
Split out of 066 on 2026-12-17. 066 uploads a backup when the user asks for one; this ticket makes
the upload happen without being asked, because the user who never thinks about backups is the one the
whole feature exists for, and a manual button never reaches him.

The split was drawn here because 066 does not need any of it, and because the central question below
cannot be answered as a footnote to a ticket that already carries OAuth, the first network
permission, the envelope format and retention.

## The question that gates this ticket

**An unattended upload needs the passphrase at the moment nobody can type it.** 066 settled that
every Drive copy is encrypted and that the app never stores the passphrase — not in Isar, not in
`SharedPreferences`, not in the keystore — on the grounds that a key the app can fetch unattended is
a key an attacker holding the device can fetch too. Background work has no one to ask. The three
exits all cost something:

- **Persist the key anyway**, in the keystore behind device credentials. Scheduling works as
  advertised, and 066's rule falls — the honest version of this is to say so and re-decide 066's
  encryption question rather than quietly weaken it
- **Scheduled uploads go out unencrypted.** Keeps the key rule intact and breaks the other half of
  066's reasoning, namely that nothing plaintext goes into a synced account
- **Only prompt while the app is in the foreground**, nudging the user to run the backup instead of
  running it for him. This is not scheduling; it is a reminder. It is also the only exit that leaves
  both of 066's decisions standing, and the only one a user who never opens the app is not helped by

Nothing below is worth refining until this is decided, because it determines whether the feature is
WorkManager plus a battery story or a notification and a date comparison.

## Open questions, to be settled during refinement
- **The key question above**, first and gating
- **Interval and trigger.** Daily, weekly, or on a data-volume signal; and whether it waits for an
  unmetered network and a charging device, which is what makes it survivable on battery
- **Doze and the OEM killers.** Android defers background work aggressively and some vendors defer it
  forever, so the feature has to behave sanely when the scheduled run simply never happens
- **Escalation**, which 066 deliberately left here: a notification once the last successful backup is
  older than some interval. Needs the notification permission and a defensible number
- **May a scheduled run prune?** 066's retention deletes the oldest beyond ten after a success. An
  unattended run doing that silently is a different proposition from the user watching it
- **Does a scheduled run report anything on success**, or only ever on the standing state in Settings

## Acceptance Criteria
_Not refined yet — the key question above gates all of it._

## Out of Scope
- Everything 066 owns: the scope, the envelope, the retention limit, the restore picker
- Everything 046 owns: the JSON format and the replace-only restore semantics
- Cross-device live sync — still the Supabase adapter's job

## Affected Tests
- Whatever schedules the work goes behind an interface like `DriveClient` does, so the suite never
  waits on a real WorkManager
- The deferred-forever case is the one worth pinning: a run that never fires must leave the standing
  state truthful rather than claiming a backup that did not happen

## Fixtures Needed
Ask during refinement. 066's `DriveClient` double should carry over; the new material is about time
and triggers rather than about transport.
