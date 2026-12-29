# MacRAR Plus 2.4.15

Project ZIPs containing Unix file symlinks can now be browsed read-only. Extraction verifies relative targets against the selected regular files, checks link payload sizes and CRCs, and creates links only after validating the staged files. A new folder is published exclusively, with a numbered name if needed. Ordinary selections retain their existing destination and collision handling. Build 29.

Staging, merge and rollback now include AppleDouble files that macOS directory listings can hide. This fixes false file-list mismatches in Finder ZIPs and ensures hidden entries receive the same validation as visible files.

# MacRAR Plus 2.4.14

Direct archive commands now return 0 on success and 1 on failure or cancellation. Extraction and integrity checks process the rest of a batch after an error. Missing compression inputs prevent partial archives. Later Finder requests preserve the original command result and open document sessions. Build 28.

This release includes the Finder and multipart improvements from 2.4.8 through 2.4.13. The extraction-only helper is based on UnRAR 7.30 and is covered by the [UnRAR license](Accelerator/unrar-license.txt).

# MacRAR Plus 2.4.13

Finder uses a modified UnRAR 7.30 decoder for eligible compressed RAR5 volumes. Consecutive literals and disjoint matches can be copied in batches while preserving solid dictionary order. Verified new folders use exclusive publication. Existing folders retain collision handling. Build 27.

# MacRAR Plus 2.4.12

Finder recognizes supported encrypted RAR5 headers before the first listing and publishes verified, fresh folders with a single exclusive rename. The standard collision flow remains available for existing destinations. Short operations avoid opening a progress window. Build 26.

# MacRAR Plus 2.4.11

Finder can extract eligible stored RAR5 volumes using a bounded pipeline with sequential writes, CRC checks and sparse output. UnRAR supplies the independent listing and supports other extraction profiles. The optional `--extract-stored` command publishes a new folder exclusively, without loading the window interface. Build 25.

# MacRAR Plus 2.4.10

Finder extraction now starts with the normal UnRAR writer. Samples of the staged output can trigger sparse extraction. Dense files no longer pay for a separate streaming attempt. Eligible single-archive launches can start verification and listing while AppKit loads. Short preparation and commit tasks avoid unnecessary windows. Build 24.

# MacRAR Plus 2.4.9

On AC power, Finder extraction can overlap two full SHA-256 passes with listing and extraction of large multipart RAR files on the startup disk. Kernel file events, identity, timestamps and volume membership are checked before publishing. Eligible stored RAR5 files with long runs of zeros can be written as sparse files. Build 23.

# MacRAR Plus 2.4.8

Verify large local archive volumes concurrently on AC power. Each part still receives a full SHA-256 check, and the original volume order is retained. Battery power, Low Power Mode, thermal constraints and an explicit Energy saver selection keep verification serial. Build 22.

# MacRAR Plus 2.4.7

Finder extraction now verifies the opening snapshot once at extraction preflight, covering both listing and preflight. This saves one full read of every volume. The final comparison before committing files and the checks for existing document listings remain in place. Build 21.

# MacRAR Plus 2.4.6

ZIP and 7z progress follows successive counters on the same line, including long single-file operations. Password diagnostics following progress updates remain visible. Build 20.

# MacRAR Plus 2.4.5

Finder test and extraction commands now list archives off the main thread and offer cancellation during long reads.

7z store mode uses Copy, and fast levels keep their smaller dictionaries under energy limits. Reopening a 7z archive with a supplied password preserves the distinction between encrypted names and encrypted data. Asynchronous password retries reuse the opening snapshot and still compare all parts after listing. Build 19.

# MacRAR Plus 2.4.4

List every RAR volume, consolidate marked file fragments and handle header password errors even when the engine also reports a missing volume. Recognize classic .z01/.zip sets and check their parts together. Give interactive archive work higher scheduling priority while retaining the configured thread and dictionary limits. Build 18.

Selected extraction uses the exact Unicode spelling stored in the archive for canonically equivalent names.

Large file verification releases each 1 MiB read buffer immediately after hashing it.

Recognize ZIP password errors printed on the same line as progress counters.

# MacRAR Plus 2.4.3

Archive loading now reads file type, size, modification time and inode directly with lstat. This avoids waiting for extended attributes on the ZIP file or its parent directories. The app still checks for symlinks and verifies the archive contents before and after listing. Build 17.

# MacRAR Plus 2.4.2

Finder requests arriving after startup now run in the existing document session. Pending commands run in sequence, and the app keeps open documents visible when a command finishes. Request validation and one-time consumption are unchanged. Build 16.

Creating an archive inside its own input directory is now blocked even when macOS reports different system path aliases for the source and destination. Progress panels no longer animate on opening or closing, so repeated operations can continue when the screen locks.

# MacRAR Plus 2.4.1

Opening several archives now reserves one window per distinct path. A retry processes only failed queue entries. Stopping a batch during listing updates all scheduled rows. Extraction protects the original archive and its volumes in both the conflict dialog and the final write plan.

Archive listings decode in one pass. The file tree is prepared off the main thread, and large searches discard superseded results. Filtered folders open in context. Empty archives and empty searches have separate actions. Build 15.

# MacRAR Plus 2.4.0

The new Finder extension puts ZIP, RAR and custom compression commands directly on the context menu. Archives get extraction destinations and integrity testing. The app menu includes extension management and a ZIP-only default setting.

Search and file-type filters now show the matching file count and total size. **Extract matches…** preserves relative paths and skips hidden children of matching folders. Explicit selections take priority in the action bar. Press ⇧⌘E to extract the entire archive. The name column adapts to the window width, and large selections use exact path and parent lookups. Build 14.

# MacRAR Plus 2.3.2

Splits the archive map into smaller SwiftUI view properties and isolates string expressions, fixing the older Swift compiler's type-checking timeout on the GitHub macOS 14 runner. Keeps the same interface and archive behavior as 2.3.1. Build 13.

# MacRAR Plus 2.3.1

Removes unused category-count scans and caches workspace summaries per listing. Selection coverage now follows parent links rather than comparing every pair of selected paths. Filter results reuse their sort order; clearing a filter does not re-sort an unchanged tree. Cheap metadata conditions run before localized text matching. Preview navigation reuses its candidate list, discards results from an outdated listing, and file icons use an evictable cache with a 128-object count limit.

Preserves exact Unicode engine arguments, fixing selected Turkish-name previews and non-ASCII 7z passwords. Unsupported ZIP password characters are rejected before work with a 7z suggestion. Old documentation screenshots containing temporary development paths are replaced with current application captures.

Energy saver thread/dictionary budgets and event-driven task tracking are preserved. No idle timers, animations or GPU workload are added. Source and engine licenses remain intact; the displayed developer is BerkDrmz.

Validation: **530 checks passed**, 100,000-entry benchmarks, native Unicode preview/navigation, filtered sort changes and password validation. A visible idle archive window used no measurable additional CPU time over a 20-second sample (0.01-second CPU-time resolution).

# MacRAR Plus 2.3.0

Simplifies the workspace: removes the sidebar, shows only name/size by default, and places Preview, Compress and Extract actions beside the current selection. With no selection, Extract asks for a destination for the whole archive. File-type filters sit in the header; More contains optional details, testing, the archive map, exports, batch work and history. Existing shortcuts and context actions remain available.

Compression starts with destination and format. Password fields appear after Protect with password; advanced engine options expand on demand. Checked password protection requires a nonempty password. The same form is used by Finder compression.

Validation: build and **505 checks passed**. Native UI verified at normal and compact window sizes, advanced options/details toggling, encrypted ZIP creation, empty-password rejection and selected encrypted-file extraction with exact output bytes. Local arm64/macOS 13+ release, ad-hoc signed.

# MacRAR Plus 2.2.1

Selected archive entries can be compressed into a new ZIP, RAR or another supported format from the inspector, context menu or ⇧⌘K. Parent paths and empty folders are preserved, temporary copies are cleaned up, and the original archive cannot be replaced. Source deletion is disabled in this flow.

Finder now labels the configurable compression workflow “MacRAR Plus • Sıkıştır…” / “MacRAR Plus • Compress…”. Install with `./build.sh install` or the application menu; macOS exposes it under Quick Actions or Services. Installation preserves unrelated workflows. No idle watcher is added.

# MacRAR Plus 2.2.0

Adds an on-demand archive map with largest files, size totals by extension and duplicate candidates based on valid CRC32 plus file size. The Locate action selects the original entry; metadata candidates never trigger deletion. Rendering is bounded while totals use every file. No extraction or idle work is needed.

Search adds quoted phrases, exclusions, file/folder and encryption filters; extension sets are compiled once per query. Adds search help, ready-made large/empty/encrypted searches, reset filters, name copying and Finder reveal.

Exports metadata to CSV/JSON from selected subtrees or filtered listing records. CSV escapes multiline names and neutralizes spreadsheet formulas; JSON preserves exact names. Writes are atomic, cancellable before commit and cannot target source archive volumes.

This local release is not uploaded to GitHub. The obsolete upstream remote was removed. Original MIT notices and human commit authors are preserved.

## 2.1.3

Build 8 also simplifies engine argument assembly for compatibility with the macOS 14/15 Swift compilers, preserving identical command options and energy budgets.

Rollback checks output ownership and contents before reclaiming files or folders. External edits survive extraction and split-publication cancellation; retained recovery copies include destination mappings. Approved overwrite targets are rechecked after backup. Preparation and engine results carry cancellation through main-thread delivery, while completed filesystem commits retain their successful result. Extreme packed-size ratios cannot crash listing, and packed-size aggregate overflow is rejected before UI construction.

Validation: **434 checks passed**, including 65 final-audit regressions. [2.1.3 technical notes](docs/plus/2.1.3.tr.md). Local arm64/macOS 13+ package, ad-hoc signed.

## 2.1.2

Creates archives privately and publishes complete output families without replacing existing volumes. Returns the real first split/SFX volume. Streamed SHA-256 revisions protect metadata-preserving external edits and changed later volumes. Rejects ambiguous input/archive paths before engines can collapse entries; empty RAR extraction succeeds. Fixes native file-picker filtering and counts all volumes in archive disk-size summaries.

Adds extraction rollback, source preservation on failed placement, late collision protection and concurrent operation locks. Mutations verify unselected entries and archive integrity; editor saves compare the actual archived bytes with the editor copy. Expensive validation runs in utility queues with no idle polling.

Validation: **369 checks passed**. Details and limits: [2.1.2 technical notes](docs/plus/2.1.2.tr.md). Local arm64/macOS 13+ package, ad-hoc signed.

## 2.1.1

Prevents renamed extraction outputs from being overwritten by another incoming entry. ZIP/7z/TAR creation and addition use literal filenames; RAR operations with wildcard-containing paths stop safely and suggest ZIP/7z. Editor saves retain the archive version from the editing session and reject external changes before or during save, while consecutive app-owned saves advance the baseline.

Source-to-Trash cleanup verifies streamed SHA-256 content against both the original sources and actual archived bytes. Sources are detached and rechecked before Trash, with restoration on failure. Normal TAR root paths and empty link metadata are accepted; links and traversal stay blocked. Password diagnostics exclude filename payloads. Closing the creation window ends its modal loop. Deleting the last RAR entry leaves a valid empty archive and retains encrypted headers. Finder's final transfer runs on its utility operation queue.

Validation and limitations: [2.1.1 technical notes](docs/plus/2.1.1.tr.md). Local arm64/macOS 13+ package, ad-hoc signed.

## 2.1.0

Adds energy saver/balanced/fast modes, thread and compression dictionary budgets, per-file collision comparison, retrying failed queue entries, preview navigation/cache, rename and nested archives, external editor write-back, compression profiles, advanced search and persisted list preferences. Source validation, copy preparation and final transfer run away from the UI thread. Active tasks prevent quitting; archive loading is cancellable.

Fixes warning exits counted as success, RAR wildcard deletion, unsafe Finder target replacement, whitespace loss in filenames, overwritten executable permissions and bundled SFX creation/output paths. Destructive source cleanup checks the source manifest and complete archive; edits preserve concurrent external changes. Includes checksum-pinned official engine downloads and a local macOS CI definition.

Local validation and known limits: [2.1.0 technical notes](docs/plus/2.1.0.tr.md).

## 2.0.0

Native archive workspace with recent archives, file categories, sortable columns, a selection inspector, Quick Look, batch extraction/testing and local activity history.

Background listing keeps the UI responsive. Extraction checks archive paths, links and destination space, stages engine output, then merges regular files into the destination. Add/delete modify a copy and replace the original after success. Source deletion occurs only after final compression and integrity verification, using Trash.

Fixed incorrect password switches, suppressed upstream pipeline failures, archive chooser format filtering, malformed imported-type registration and unsupported RAR4 creation. Keeps the original MacRAR license and engine notices.

Local arm64/macOS 13+ build, ad-hoc signed. Link-containing archives are intentionally rejected; split archives cannot be edited.
