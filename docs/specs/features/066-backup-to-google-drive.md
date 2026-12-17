# Backup to Google Drive

| Field | Value |
|-------|-------|
| **Type** | Feature |
| **Epic** | None |
| **Domain** | Infra |
| **Blocked By** | 046 |
| **Status** | Ready |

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

## Open questions, to be settled during refinement

### Settled: the Drive copy is always encrypted
Every upload is encrypted with a passphrase the user sets, and the app never stores it — no
"remember this" box, no keystore copy, because a key the app can fetch unattended is a key an
attacker with the device can fetch too.

Plaintext was rejected because 046's plaintext answer rests on two things Drive takes away: the user
picks the destination, and the file does not leave the device unless he moves it himself. In an
account the file is indexed, synced onward and one wrong tap from being shared, so the sandbox
argument in `decisions.md` cannot be stretched over it. An optional passphrase was rejected because
the default would be making the decision rather than the user, and restore would have to recognise
two formats forever to serve a choice almost nobody revisits.

The objection to a mandatory passphrase is real and not waved away: a forgotten passphrase destroys
the backup at the exact moment it is needed, with the phone already gone. What answers it is that
046 still exists and stays plaintext and local. The two destinations now carry two different risk
profiles on purpose — the off-site copy trades recoverability for confidentiality, the local copy
does the reverse — so forgetting the passphrase costs the off-site copy, not the ability to restore.
Whoever wants a guaranteed-readable backup keeps 046's file; that is what it is for.

This is an envelope, not a second format: the payload stays 046's JSON with its `schemaVersion`, and
restore asks for the passphrase only when it finds an envelope. 046 therefore remains the owner of
the format, as the Out of Scope section already says.

### Settled: `drive.file`, and the file is visible in My Drive
The scope is `drive.file`, which lets the app see only what it created itself, and the backup lands
as an ordinary file in its own folder in My Drive rather than in the hidden app-data area.

The encryption decision above is what moved this one. The case for `drive.appdata` was that an
invisible file cannot be shared by mistake — but once the payload is an encrypted envelope, a
mistaken share leaks a blob, so the argument loses most of its weight. What survives is the
recovery story, and there the visible file is strictly better: the user can download it on a fresh
device and feed it to 046's local-file restore without installing this app or passing a consent
screen at all. That is a second escape hatch next to the local copy, and it costs nothing.

The consent trade the open question assumed does not really exist. `drive.file` is not the broad
`drive` scope; its consent screen covers only files the app itself created, so choosing visibility
does not buy a wider prompt. The broad `drive` scope is rejected outright — nothing here needs to
read files the app did not write.

### Settled: a status row carries the failure, not a dialog
Settings shows the backup's standing state — `Letztes Backup: <date>` — and switches to a warning
appearance with the reason when the last attempt failed. A manual upload reports its own failure
inline at the action that triggered it.

The question conflates two cases that need different answers. For a manual upload the user is
standing in front of the screen, so the failure is already visible the moment it happens and a
dialog only adds a tap. The case the question is really about — a backup that silently did not
happen — cannot occur without unattended runs, and those arrive with scheduling, which is still
open below. So the escalation belongs to whichever ticket brings scheduling, not here.

A dialog on every failure was rejected for the reason the question itself names: a recurring offline
state makes it reflex-dismissed, after which it is decoration. A stale-backup notification was
rejected for now because it needs the notification permission and a defensible `N`, and both are
scheduling's to argue.

What this does require is that the last attempt's outcome is persisted, not held in memory, so the
row is still truthful after a restart.

### Settled: ten timestamped generations, pruned by the app
Each upload writes a new file whose name carries its timestamp, and after a successful upload the
app deletes everything beyond the newest ten. The limit is a constant in code, not a setting.

A single overwritten file was rejected because of what 046's restore does: it replaces everything.
One copy means one rescue point, and a backup taken from an already-damaged database overwrites the
last good one — damage to budget data is not loud, so this can happen unnoticed and only surface
weeks later. Generations are the cheap insurance against exactly that.

Ten rather than two or three because the payload is small — JSON over a personal budget, amounts as
int64 cents — so the quota argument that normally caps retention does not apply here. What is being
bought is time-depth against unnoticed corruption, and ten uploads is a meaningful stretch of that
while still being a folder a human can read. Keeping everything was rejected for the other side of
the same point: the app owns this folder now, and an endless visible list makes the restore picker
worse every month.

Pruning only runs after an upload has succeeded, so a failed attempt never costs a generation. With
`drive.file` the app can only see and delete files it created itself, so the pruning pass cannot
reach anything of the user's.

### Settled: scheduling splits off to 067
Scheduling leaves this ticket and becomes 067, blocked by 066. 066 stays a manual upload.

046 pushed scheduling here on sound grounds — a Drive folder is a destination background work can
write to unattended, which a one-shot save-dialog URI is not — but it collides head-on with the
encryption decision at the top of this section. An unattended upload needs the passphrase at the
moment nobody is there to type it, and the app deliberately does not store it. Either scheduled
uploads give up encryption, or the key gets persisted somewhere and the "no key the app can fetch
unattended" rule falls, or scheduling only ever runs while the user is present, which is not
scheduling. That is 067's gating question, and it is too big to decide as a footnote here.

The split also keeps 066 to one risk at a time: it already carries OAuth, the first network
permission, the envelope format and retention. Dropping scheduling altogether was rejected because
the user who never thinks about backups is the one the feature exists for — the need is real, it is
just not answerable until 067 resolves the key question.

### Settled: restore reads from Drive, through 046's restore
The app lists its own generations with their dates, the user picks one, enters the passphrase, and
the decrypted payload goes into 046's existing restore path unchanged. No new scope — `drive.file`
already covers reading files the app created — and no second restore implementation.

Upload-only was rejected on two counts. It would leave a backup feature that provably works in one
direction, reachable only by a detour through the Drive app; and it would strand the retention
decision above, which is justified by a restore picker that would then not exist. Deferring the
read half to a follow-up ticket fails for the same reason, with the addition that 036's destructive
device round needs a restore to be safe at all.

The downloaded-file route stays available regardless — that is the escape hatch the scope decision
bought, and it is what makes a forgotten OAuth state or a revoked token survivable.

## Acceptance Criteria

### Account and permission
- [ ] The manifest gains `android.permission.INTERNET`, and this ticket's commit is the one that adds
      it — no earlier commit sneaks it in
- [ ] Google sign-in requests the `drive.file` scope and nothing wider; the broad `drive` scope
      appears nowhere in the code or the consent configuration
- [ ] Signing out revokes the stored token and leaves the uploaded files untouched
- [ ] All network traffic goes through one `DriveClient` interface; no widget, provider or service
      calls `googleapis` directly

### Uploading
- [ ] A button uploads the backup to a folder the app owns in My Drive, as an ordinary visible file
- [ ] The payload is 046's JSON with its `schemaVersion`, wrapped in an encrypted envelope — the
      envelope is the only difference from 046's file, and the JSON itself is unchanged
- [ ] The upload always encrypts; there is no setting, flag or debug path that uploads plaintext
- [ ] The passphrase is asked for at upload time and never persisted — not in Isar, not in
      `SharedPreferences`, not in the Android keystore; a test pins that no write path stores it
- [ ] The file name carries the timestamp of the upload
- [ ] The screen states that the Drive copy is encrypted and that a forgotten passphrase cannot be
      recovered, as body text — matching 046's rule that the plaintext warning is not behind an icon

### Retention
- [ ] After a successful upload the app deletes its own files beyond the newest ten
- [ ] The limit is a named constant in code, not a user-facing setting
- [ ] A failed upload prunes nothing — a generation is only ever spent by a success
- [ ] Pruning touches only files the app created; a test pins that the delete pass is scoped to them

### Restoring from Drive
- [ ] Restore lists the app's own generations with their dates, newest first, under the title
      `Welche Sicherung?`
- [ ] Picking one asks for the passphrase, decrypts, and hands the payload to 046's existing restore
      — including its confirmation step, its `schemaVersion` rules and its all-or-nothing replace
- [ ] A wrong passphrase is refused with a readable message and nothing is written; the existing data
      is intact afterwards
- [ ] A file downloaded from Drive by hand still restores through 046's local-file path, without this
      app's sign-in — the escape hatch the scope decision bought
- [ ] No second restore implementation exists; 046 owns the format and the replace semantics

### Failure reporting
- [ ] Settings shows `Letztes Backup` with the date of the last successful upload, and a warning
      appearance plus the reason when the last attempt failed
- [ ] That outcome survives a restart — it is persisted, not held in memory
- [ ] No dialog is raised on upload failure; a manual upload reports inline at its own action
- [ ] Offline, a revoked token and a full quota each produce a distinct readable reason, and each is
      covered through the `DriveClient` interface

### Gate
- [ ] `make check` green

## Out of Scope
- Everything 046 owns: the JSON format, the `schemaVersion` rules, the replace-only restore semantics
- Any provider other than Google Drive
- Cross-device live sync — that remains the Supabase adapter's job
- Scheduled or background uploads, and the question of whether they can encrypt at all — that is 067
- A stale-backup notification, for the same reason: it needs a defensible interval, which only
  scheduling can argue

## Affected Tests
- The Drive client goes behind an interface, like `SyncAdapter` and `DuplicateChecker`, so nothing in
  the suite talks to Google
- The upload-failure paths are testable through that interface and should be, since they are the ones
  that decide whether the feature can be trusted
- The envelope gets a round-trip suite of its own: encrypt, upload, read back, decrypt, and the
  payload is byte-identical to 046's JSON — plus the wrong-passphrase refusal
- Retention through the fake client: eleven uploads leave ten files, a failed upload leaves the count
  alone, and the delete pass never names a file the app did not create
- The restore picker as a widget test over the fake client, which is why the client is an interface:
  Isar never completes inside `testWidgets`, so the listing path needs a `Local` double
- The OAuth consent flow is the one thing tests cannot cover; it lands in a device checklist, and so
  does the real upload against a real account

## Fixtures Needed
No new content fixture. 046's generated graph is the payload, and the envelope is produced inside the
test rather than committed — a stored encrypted file would age silently the moment 046's JSON moves,
and its passphrase would have to sit in the test code to be of any use.

The one new thing is a `DriveClient` double with scriptable responses: success, offline, revoked
token, quota exhausted, and a sequence of eleven uploads for the retention pass. Nothing real lands
in git, which keeps the rule that no actual document or account artefact is committed.
