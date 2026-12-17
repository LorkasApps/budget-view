# Backup: a local JSON file, and restoring it

| Field | Value |
|-------|-------|
| **Type** | Feature |
| **Epic** | None |
| **Domain** | Infra |
| **Blocked By** | None |
| **Status** | Ready |

## Priority note (2026-08-24)
Deliberately skipped in the refinement pass of 2026-08-24 and left `Draft`. It becomes relevant once the receipt chain
(`043` → `044` / `045`) works — but **before** the `036` device round: that pass creates and deletes real data on a real
device, and it should not run while nothing can be restored.

## Description
Everything this app knows lives in one Isar database inside the app sandbox. Uninstall the app, lose the phone, or wipe it,
and the data is gone: statements would have to be re-imported, categories rebuilt, tagging rules relearned, and every
line-item typed by hand — the receipts themselves are never persisted, by decision.

Wanted: a backup written to a local file, and a restore that reads it back.

Google Drive was split out to **066** during refinement on 2026-11-30. It is the half that brings
OAuth, `googleapis` and the app's first internet permission, and none of that is needed for the
reason this ticket exists: before 036's device round creates and deletes real data on a real device,
what has to exist is a *restore*, not an upload.

## What makes this bigger than an export button

**The first network access is no longer in here.** Nothing goes online today: the sync layer is a local stub with a change
queue, OCR runs on-device, no parser fetches anything, and the manifest declares no internet permission. That stays true
after 046 — the file is written through the system save dialog and never leaves the device by itself. 066 owns the
permission and everything that follows from it.

**The database is deliberately unencrypted.** `decisions.md` accepted that because Android's file-based encryption plus the
app sandbox cover a local single-user app. A backup file breaks that reasoning by design: it leaves the sandbox. A plaintext
copy of every booking, counterparty and receipt position in a Drive folder is a different threat model from the one that was
signed off.

**Backup is not the sync stub.** The Supabase adapter and the change queue exist for continuous replication. A backup is a
point-in-time copy for disaster recovery. They can share a serialisation format, but confusing the two would produce a
half-sync that neither restores cleanly nor syncs reliably.

**Restore is the hard half.** Writing a file is an afternoon; reading one back into a schema that has moved on is the part
that decides whether the feature is worth anything. `kDbSchemaVersion` is at 4 and rises with every field.

## Decisions (refined 2026-11-30)

**Format: JSON per entity**, with a `schemaVersion` header. Not a copy of the Isar file. A file copy
is exact and an afternoon's work, but it is only restorable into a matching schema — so the newest
backup becomes unrestorable the moment the app adds a field, which is the opposite of what a
disaster-recovery feature is for. JSON also serialises as pure logic, so it tests without Isar at
all; that matters here, because Isar never completes inside `testWidgets`. The cost accepted: one
codec per entity, kept in step with the model by hand.

**Restore replaces everything**, behind one confirmation that names what is about to be lost and
what is about to arrive. Merging was rejected: it needs a collision rule per entity, and an entity
edited on both sides has no correct answer without the per-field timestamps the model does not
carry. That is replication, and this ticket is explicitly not the sync stub. The real case is a new
or wiped phone, where there is nothing to merge against anyway.

**No encryption in 046.** The file is plaintext JSON and the UI says so in plain words rather than
in a help text. A passphrase was rejected because a forgotten one destroys the backup at exactly the
moment it is needed, and this ticket must not acquire its own way to fail during a disaster. This
is a real narrowing of `decisions.md`' sandbox argument, and it holds only because the user chooses
the destination themselves. **066 cannot inherit it:** Drive takes the file out of the user's hands,
so encryption is a question 066 has to answer before it uploads anything.

**Local target: the system save dialog.** The user picks the location, so the file survives an
uninstall — a fixed app-visible folder would be deleted with the app and defeat the purpose.

**The app keeps no copies and deletes nothing.** Once the file is handed to the save dialog it
belongs to the user and to their file manager. No retention count, no cleanup job, no list of past
backups inside the app — all of which would otherwise need a storage permission to be truthful.

**Manual button, no scheduling.** Scheduling needs WorkManager, a battery story, and a destination
it can write to unattended, which a one-shot save dialog URI is not. It is genuinely the only
variant that helps someone who never thinks about backups, so it is noted as a follow-up rather than
dismissed — but it belongs after 066, where a Drive folder gives background work somewhere to write.

**An older backup is accepted, a newer one is refused.** A `schemaVersion` below the current one is
read with the fields it has; one above it is refused with a readable message, since a backup from a
future version can contain fields this build cannot place. Fields missing from an older file are
defaulted, and the restore **reports which ones were defaulted** rather than filling them silently —
a silent default here is indistinguishable from data loss.

## Acceptance Criteria

### Writing a backup
- [ ] A button writes one JSON file through the system save dialog, to a location the user picks
- [ ] The file carries `schemaVersion` (currently `kDbSchemaVersion` = 4) and the time it was written
- [ ] Every persisted entity is present: accounts, transactions, categories, tagging rules and line
      items — a round-trip of a populated database loses nothing
- [ ] Money stays int64 cents through the round-trip, and "not set" stays `null` rather than becoming
      `0` or `""`
- [ ] The save screen states that the file is unencrypted and readable by anyone holding it, as body
      text on the screen — not behind an info icon
- [ ] No internet permission is added to the manifest, and nothing in the app reaches the network

### Restoring a backup
- [ ] Restore reads a file picked by the user and **replaces** all existing data
- [ ] It asks first, naming the counts on the device and the counts plus the date in the file; the
      destructive action is the non-default button
- [ ] A `schemaVersion` above the current build is refused with a readable message and nothing is
      written
- [ ] A `schemaVersion` below the current build is accepted, and the result screen lists which fields
      were defaulted because the older file did not carry them
- [ ] A malformed or truncated file is refused with a readable message, and the existing data is
      still intact afterwards — the replace is all-or-nothing, never half-applied
- [ ] After a restore the app shows the restored data without a manual restart

### Gate
- [ ] `make check` green

## Out of Scope
- Google Drive, OAuth, and the internet permission — **066**
- Scheduled or background backups — a follow-up after 066, which needs a destination that can be
  written to unattended
- Merging a backup into existing data; replace is the only mode
- Encryption of the local file; **066** must settle it for the Drive path
- Backing up the receipts and statements themselves; they are never persisted, so there is nothing to copy
- Cross-device live sync — that is the Supabase adapter's job, not this ticket's

## Affected Tests
- Serialisation and restore are pure logic and belong in unit tests: the full round-trip, the refusal
  of a newer `schemaVersion`, the defaulted-field report for an older one, and the truncated file
  leaving existing data intact
- The file-system side goes behind an interface with a `Local` implementation, like the other
  cross-cutting services, so a widget test can drive the save and restore screens without touching
  Isar or a real file
- Everything OAuth moved to 066 with the Drive half

## Fixtures Needed
No committed backup file. A file that encodes the whole schema goes stale with every field added, and
a stale fixture here would assert the wrong shape rather than fail loudly.

Instead the fixtures are **generated in the test** from a known entity graph, the way 055 and 061
build theirs from the dump rather than from a typed-out literal: write the graph, encode it, decode
it, compare. The one hand-written artifact worth keeping is a small file stamped with an *older*
`schemaVersion`, since that path cannot be produced by the current encoder — and it is short enough
to stay readable.
