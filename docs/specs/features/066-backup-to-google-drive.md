# Backup to Google Drive

| Field | Value |
|-------|-------|
| **Type** | Feature |
| **Epic** | None |
| **Domain** | Infra |
| **Blocked By** | 046 |
| **Status** | Draft |

## Description
Split out of 046 on 2026-11-30. 046 writes a backup to a local file the user places themselves and
reads it back; this ticket uploads that same file to Google Drive so that losing the phone does not
lose the backup along with it.

The split was drawn here because 046 needs none of what follows below, and 036's device round needs
046 rather than this: a restore is what makes a destructive device pass safe, an upload is not.

## What this ticket brings that 046 did not

**The app's first network access.** Nothing goes online today — the sync layer is a local stub with a
change queue, OCR runs on-device, no parser fetches anything, and the manifest declares no internet
permission. That absence has so far been a property worth having, not an oversight. This ticket ends
it, and the manifest change is the visible part of a larger one: an app that can reach the network
can also leak, and every later feature inherits the permission.

**OAuth and an account on the device.** A Google account, a consent screen, `googleapis`, token
storage and token refresh — and a failure surface that is mostly other people's servers.

**Encryption becomes unavoidable.** 046 writes plaintext JSON and says so on the screen, which holds
only because the user chooses the destination. Drive removes that: the file lands in an account, is
indexed, is synced onward and may be shared by one wrong tap. The `decisions.md` sandbox argument
does not stretch this far, so **046's plaintext decision must not be inherited** — it has to be
decided again here, before anything is uploaded.

## Open questions for refinement
- **Encryption:** the question 046 deferred. A passphrase protects the uploaded file but can be
  forgotten, destroying the backup at the moment it is needed. The alternative is relying on the
  account's own security, which means the backup is as safe as the Google password and no safer.
  This is the question that gates the rest of the ticket
- **Drive scope:** `drive.appdata` — invisible to the user, not easily handed to another device, and
  a narrow consent screen; or a normal file in My Drive — visible, portable, shareable, and one wrong
  tap from being shared. The narrow scope is the smaller consent and the worse recovery story
- **What happens when upload fails?** Offline, revoked token, quota full. A backup that silently did
  not happen is worse than no backup feature, so the failure has to be visible — but a modal on every
  failure trains the user to dismiss it
- **How many copies live in Drive, and who deletes the old ones?** 046 deliberately keeps none and
  deletes nothing, because the user owns the file. In Drive the app does own them, so retention
  becomes a real decision
- **Scheduling, which 046 pushed here.** A Drive folder is a destination background work can write to
  unattended, which a one-shot save-dialog URI is not. It needs WorkManager and a battery story, and
  it is the only variant that helps someone who never thinks about backups. Possibly its own ticket
  again rather than part of this one
- **Does restore read from Drive too**, or only from a local file that the user downloaded first?

## Acceptance Criteria
_Not refined yet — the questions above come first, and encryption gates them._

## Out of Scope
- Everything 046 owns: the JSON format, the `schemaVersion` rules, the replace-only restore semantics
- Any provider other than Google Drive
- Cross-device live sync — that remains the Supabase adapter's job

## Affected Tests
- The Drive client goes behind an interface, like `SyncAdapter` and `DuplicateChecker`, so nothing in
  the suite talks to Google
- The upload-failure paths are testable through that interface and should be, since they are the ones
  that decide whether the feature can be trusted
- The OAuth consent flow is the one thing tests cannot cover; it lands in a device checklist

## Fixtures Needed
Ask during refinement. 046's generated graph should be reusable as the payload, so the new material
is about transport and failure rather than about content.
