# Helpers

Python 3, stdlib only. Read-only unless prefixed `mutate_`. Operate on `.claude/` + git metadata only. Never scan source code.

## `check.py`

Wraps `make check`: runs it, writes the **full** output to `.claude/tmp/check.log` (gitignored), pipes the same output through `test_summary.py`, and prints the log path. Preferred entry point — `test_summary.py` alone throws the detail away, and a hand-written `tee "$TMPDIR/check.log"` lands in the shell's `$TMPDIR`, which is **not** the agent's, so the agent cannot read it back.

**Usage:** `./.claude/helper/check.py [target] [--context N]`

**Args:**
- `target` (optional, default `check`) — make target to run, e.g. `test`
- `--context N` (optional, default `3`) — forwarded to `test_summary.py`

**Output:** the `test_summary.py` report, then `full log: .claude/tmp/check.log`. stderr is merged in, as `test_summary.py` requires.

**Example:**

    $ ./.claude/helper/check.py
    322 passed, 0 failed, 2 skipped

    full log: .claude/tmp/check.log

**Exit codes:** `0` clean, non-zero from `test_summary.py` or from `make` otherwise.

**Note:** Flutter cannot run in the agent sandbox — the user runs this and pastes the summary; the agent then reads `.claude/tmp/check.log` directly when the summary is not enough.

## `test_summary.py`

Compacts `make check` output (`flutter analyze` + `flutter test`) down to failures only, so raw passing-test noise never has to be dumped into an LLM context.

**Usage:** `make check 2>&1 | ./.claude/helper/test_summary.py [flags]`

**Always merge stderr.** `flutter test` writes its exception dumps to stderr while the failing `[E]` progress line goes to stdout. Piping stdout alone reduces every widget failure to a useless `Test failed. See exception logs above.`

**Args:**
- `--context N` (optional, default `3`) — lines of stack trace to keep per failure
- `--format {dart,auto}` (optional, default `auto`) — parser to use; `auto` currently resolves to `dart` (flutter analyze + flutter test output). Kept simple so more formats can be added later.
- `--skip-info` (optional, default off) — drop flutter analyze `info` findings. Off by default: `flutter analyze` exits non-zero on `info`, so hiding them hides the reason `make check` failed.

**Output:** an optional `ANALYZE` heading listing analyze findings (with the issue tally when reported), then one block per failing test (test name, assertion/first message line, up to `--context` stack lines), blocks separated by `---`, ending with a single summary line such as `12 passed, 1 failed, 0 skipped` (or `summary unavailable` if counts can't be determined — e.g. when `make check` aborts at the analyze step before any test runs).

**Example:**

    $ make check | ./.claude/helper/test_summary.py
    ANALYZE (1 issue(s) reported)
    error • Undefined name 'foo' • lib/foo.dart:10:5 • undefined_identifier
    ---
    Widget shows balance
    Expected: <5>
      Actual: <4>
    test/widgets/balance_test.dart 45:5  main.<fn>
    ---
    12 passed, 1 failed, 0 skipped

**Exit codes:** `0` analyze clean and all tests passed, `1` any analyze issue or test failure, `2` input was empty or could not be parsed.

## `line_length.py`

Lists Dart lines over a width limit. A diagnostic, not a gate: nothing in `analysis_options.yaml` enables `lines_longer_than_80_chars`, and the repo has pre-existing long lines (mostly `import 'package:...'`, which `dart format` never rewraps). It exists because `dart format` cannot run in the agent sandbox, so wrapping is otherwise unverifiable from there.

**Prints positions and lengths only, never line content** — the one way a source-touching helper stays compatible with the "no source code in context" rule. Read it as a tally, not as a diff.

**Usage:** `./.claude/helper/line_length.py [paths...] [--max N] [--changed] [--quiet]`

**Args:**
- `paths` (optional, default `lib test`) — files or directories to scan; `*.g.dart` is always skipped
- `--max N` (optional, default `80`) — width limit
- `--changed` (optional) — only files modified against `HEAD`, **including untracked ones** (`git diff` alone never lists new files, which are exactly the ones worth checking). Ignores `paths`
- `--quiet` (optional) — per-file counts instead of individual positions

**Output:** tab-separated `<path>:<line>\t<length>`, or `<path>\t<count>` with `--quiet`, then a tally line.

**Example:**

    $ ./.claude/helper/line_length.py --changed --quiet
    lib/features/tagging/data/tagging_rule.dart	1
    2 line(s) over 80 chars in 12 file(s)

**Exit codes:** `0` nothing over the limit (or nothing to scan), `1` at least one line over the limit.

## `ticket_status_count.py`

Spec progress from the two index tables under `docs/specs/` — counts per epic/domain/type, or lists the specs behind one status. Both indexes are read and merged, because features and bugs sit in separate directories but share one number sequence. A number appearing in both is an error and aborts with exit 2.

**Usage:** `./.claude/helper/ticket_status_count.py [--by {epic,domain,type}] [--status STATUS] [--index PATH ...]`

**Args:**
- `--by` (optional, default `epic`) — grouping for the count matrix
- `--status` (optional) — list matching specs instead of counting: `Draft`, `Ready`, `In Progress`, `Done`. `Draft (post-V1)` is normalised to `Draft`
- `--index` (optional, default the features and bugs indexes) — one or more index files to read instead

**Output:** matrix mode is tab-separated `<group>\ttotal\t<one column per status present>` with a trailing `TOTAL` row. List mode is tab-separated `<id>\t<epic>\t<domain>\t<blocked by>\t<summary>`, ascending by id.

**Example:**

    $ ./.claude/helper/ticket_status_count.py
    epic    total   Draft   Ready   Done
    Accounts        2       0       0       2
    Import  4       0       1       3
    Setup   3       0       0       3
    TOTAL   23      1       14      8

    $ ./.claude/helper/ticket_status_count.py --status Ready
    009     Import  Transaction     006, 008        Duplicate detection (tx-level + doc-level SHA-256)

**Exit codes:** `0` OK, `1` an index file not found, `2` table malformed, no spec rows, or a duplicate id across the two indexes, `3` no spec matched `--status`.

## `doc_section.py`

Extract one section from a doc under `docs/` instead of reading the whole file — the cheap path once a doc passes ~150 lines (`receipt-scan.md`, `import.md`).

A bare filename is resolved against the `docs/` subdirectories in this order: `development/reference`, `development/adr`, `operations/troubleshooting`, `specs/features`, `specs/bugs`, then `docs/` itself. So `import.md` and `0149-merchant-segment-cut-at-refr.md` both work without naming a directory.

**Usage:** `./.claude/helper/doc_section.py <file> <heading> [--depth N]` or `./.claude/helper/doc_section.py <file> --list`

**Args:**
- `file` (required) — bare filename resolved as above, or any path
- `heading` (required unless `--list`) — case-insensitive substring of the heading text
- `--depth N` (optional, default 6) — deeper nested headings end the section instead of being included
- `--list` (optional) — print every heading instead of extracting: `<line>\t<level>\t<text>`

**Output:** raw markdown of the matched section — heading plus body up to the next same-or-higher-level heading.

**Example:**

    $ ./.claude/helper/doc_section.py import.md --list
    1       1       Import
    7       3       ImportedSource Entity (`data/imported_source.dart`)

    $ ./.claude/helper/doc_section.py receipt-scan.md "Providers"
    ## Providers
    ...

**Exit codes:** `0` OK, `1` file not found, `2` heading not found, `3` ambiguous match (prints the candidates and their line numbers).

## `guard_paths.py`

Not called by hand — this is the `PreToolUse` hook wired in `.claude/settings.json`. It is the backstop behind `permissions.deny`: deny rules match the path as written, while the hook also resolves it, weighs the file, and sees `Bash` readers (`cat .env`) that no path-based rule covers. Inspects paths and sizes only, never contents.

**Usage:** reads hook JSON on stdin. `./.claude/helper/guard_paths.py [--max-bytes N]`, or `--self-test` to run the built-in cases.

**Args:**
- `--max-bytes N` (optional, default 65536) — `Read` above this size is rejected. Calibrated against the largest legitimate file in the repo (`pdf_import_screen.dart`, 748 lines / 26 KB) so real source always fits
- `--self-test` (optional) — run the 16 built-in cases and exit

**Output:** nothing when the call is fine. Otherwise one JSON object with `permissionDecision`:
- `deny` — secrets (`.env`, `secrets/`, `*.pem|jks|keystore|p12|pfx`, `key.properties`, SSH keys, `.npmrc`, `.netrc`, `credentials[.json]`), ballast (`build/`, `dist/`, `node_modules/`, `vendor/`, `coverage/`, `.next/`, `.venv/`, `__pycache__/`, `.dart_tool/`, `*.g.dart`, `*.lock`, `*.min.js|css`, `*.map`, `libisar.*`), or oversized. The secret and ballast lists are kept in step with `permissions.deny` in `.claude/settings.json` — the deny rules cover the file tools, this hook is what also sees `cat .npmrc`. `.claude/tmp/check.log` is deliberately **not** blocked — reading it after a failed gate is the documented workflow above; the size check governs it instead, so slice it with `offset`/`limit`
- `ask` — raw documents (`*.pdf`, `*.heic`). Not blocked: the repo holds no fixture PDFs by decision (`decisions.md`, 2026-08-11), so one appearing here is real bank data, and handing it over deliberately is legitimate — it just must never load silently

**Example:**

    $ echo '{"tool_name":"Read","tool_input":{"file_path":"pubspec.lock"}}' | ./.claude/helper/guard_paths.py
    {"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", ...}}

    $ ./.claude/helper/guard_paths.py --self-test
    PASS: 16 cases

**Exit codes:** `0` always for hook calls (a guard that crashes must not block the tool); `--self-test` returns `1` on a failed case.

## `pdf_dump_to_fixture.py`

Turn a receipt-PDF word dump into a Dart test fixture. The dump under `.claude/tmp/` is gitignored and no PDF is ever committed (`decisions.md`, 2026-08-10/11), so the generated Dart file is the artifact that keeps a real layout testable.

**Usage:** `./.claude/helper/pdf_dump_to_fixture.py <dump> --name NAME --out PATH`

**Args:**
- `dump` (required) — tab-separated word dump, columns `page left top width height text`; a header row is detected and skipped
- `--name` (required) — Dart identifier stem. `--name picnicInvoice` emits `picnicInvoiceDump` and `picnicInvoiceWords()`
- `--out` (required) — Dart file to write, overwritten in place

**Output:** the Dart file, plus one tab-separated progress line on stderr: `<path>\t<N> words\t<P> pages`.

Coordinates are emitted as a raw-string table with a six-line parser rather than as `ReceiptWord` literals: `dart format` spreads each literal over nine lines, so a 1188-word dump would be a 9500-line file instead of a 1200-line one. The raw string is also format-stable, so `pre-commit`'s `format-check` never rewrites it.

**Example:**

    $ ./.claude/helper/pdf_dump_to_fixture.py .claude/tmp/picnic_pdf_words.tsv \
        --name picnicInvoice \
        --out test/features/drilldown/scan/data/picnic_pdf_fixture.dart
    test/features/drilldown/scan/data/picnic_pdf_fixture.dart	1188 words	5 pages

**Exit codes:** `0` OK, `1` dump missing, malformed column count, unparseable coordinate, or content holding `'''` (which cannot go in a raw string).
