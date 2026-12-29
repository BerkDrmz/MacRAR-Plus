# MacRAR Plus

**2.4.15** opens project ZIPs with relative file links such as `node_modules/.bin`. Extract the project together so each link has its target. MacRAR Plus uses a fresh folder and keeps any earlier copy intact. It also verifies hidden `._` files in Finder ZIPs. [Release notes in Turkish](docs/plus/2.4.15.tr.md)

## Finder performance comparison

The following medians come from 2.4.13 tests with the app already open, using encrypted, compressed, four-part RAR5 archives.

| Output | MacRAR Plus | UnRAR 7.23 | Time reduction |
|---|---:|---:|---:|
| 1 GiB normal | 1.126 s | 1.413 s | 20.3% |
| 1 GiB solid | 1.115 s | 1.435 s | 22.3% |
| 4.125 GiB solid | 5.065 s | 5.861 s | 13.6% |

Apple M4, 16 GB, internal disk, AC power. Four rounds for each 1 GiB test and three for the larger test. Finder requests were compared with direct UnRAR extraction. Results apply to this data and hardware. Performance was not remeasured for 2.4.14. [Raw times and methodology in Turkish](docs/plus/2.4.13-Finder-performance.tr.md)

**2.4.14** returns exit code 1 when an archive command fails or is cancelled. Batch extraction and integrity checks continue after an error and report the overall result. [Turkish release notes](docs/plus/2.4.14.tr.md)

**2.4.13** accelerates compressed multipart RAR5 extraction in Finder, including solid archives. Builds use the [UnRAR source](https://www.rarlab.com/rar_add.htm) under its [own license](Accelerator/unrar-license.txt). Cache the pinned source in `tools/unrarsrc-7.3.3.tar.gz` for offline builds. [Turkish release notes](docs/plus/2.4.13.tr.md)

**2.4.12** shares the native, exclusive new-folder extraction path with Finder and avoids an extra listing for supported password-protected headers. [Release notes in Turkish](docs/plus/2.4.12.tr.md)

**2.4.11** adds a native data path for eligible multipart RAR5 stored files and a noninteractive `--extract-stored` mode. [Release notes in Turkish](docs/plus/2.4.11.tr.md)

**2.4.10** avoids starting UnRAR twice for dense stored files during eligible Finder extractions. [Release notes in Turkish](docs/plus/2.4.10.tr.md)

**2.4.9** overlaps verification with Finder extraction for large local multipart RAR files on AC power and avoids writing long runs of zeros in eligible stored files. [Release notes in Turkish](docs/plus/2.4.9.tr.md)

**2.4.8** verifies large local archive volumes in parallel on AC power. [Release notes in Turkish](docs/plus/2.4.8.tr.md)

**[MacRAR Plus 2.4.7](https://github.com/BerkDrmz/MacRAR-Plus/releases/tag/v2.4.7)** removes one full archive read from Finder extraction, including multipart archives. [Release notes in Turkish](docs/plus/2.4.7.tr.md)

**2.4.6** keeps progress moving during long ZIP and 7z operations. [Release notes in Turkish](docs/plus/2.4.6.tr.md)

**2.4.3** reads the file status needed for opening ZIP archives without requesting extended attributes for the archive or its parent folders. [Release notes in Turkish](docs/plus/2.4.3.tr.md)

**2.4.1** keeps each archive in its own window when opening several at once. Large searches run in the background. Open a folder in the results to return to its location in the tree. Extraction protects the source archive and its volumes from overwrite. [Release notes in Turkish](docs/plus/2.4.1.tr.md)

**[MacRAR Plus 2.4.0](https://github.com/BerkDrmz/MacRAR-Plus/releases/tag/v2.4.0)** adds direct Finder commands for ZIP, RAR and extraction. Inside the app, [filtered extraction](docs/plus/2.4.0.tr.md) lets you search for `ext:pdf` or choose a file type, check the total size and click **Extract matches…** to keep the folder structure.

An enhanced native macOS archive workspace. Original source copyright notices and the MIT license are preserved in [LICENSE](LICENSE). See [Türkçe kullanım ve teknik notlar](README.tr.md) for complete setup, behavior and limitations.

MacRAR Plus developer: [BerkDrmz](https://github.com/BerkDrmz).

Requires Apple Silicon and macOS 13 or later. Run `./build.sh` and `./package.sh` to prepare a local ZIP and DMG in `dist/`. Published builds are available from [GitHub Releases](https://github.com/BerkDrmz/MacRAR-Plus/releases).

Choose **MacRAR Plus → Finder Context Menu…** to check or enable the Finder extension. Right-click files or folders to create ZIP and RAR archives or choose compression settings. Right-click archives to extract in place, into named folders, or to a chosen destination, or to test integrity. **Set as Default for ZIP Files** changes the ZIP association independently. Existing Quick Actions remain available.

Use **Tools → Archive map** (⇧⌘M) to find the largest files, type totals and duplicate candidates without extracting the archive. Candidate groups match size and CRC32; they do not prove identical contents and never delete files automatically. **Locate** selects the file in the archive. The map shows up to 50 files/types/groups, and 20 members per group, while totals cover the complete archive.

Search supports `"annual report" -backup ext:pdf type:file encrypted:no`, `size>10MB`, `after:2026-01-01` and `before:2026-12-31`. Wildcards remain literal. **Tools → Search guide** explains the syntax, with ready-made searches for large, empty and encrypted files. **⇧⌘F** clears search and category filters.

The bottom **Extract…** button prioritizes selected items. Selecting a folder includes its entire contents. Without a selection, a filter extracts just the matching files. If only folders match, select a folder to include its contents. **File → Extract entire archive…** (⇧⌘E) works with or without a filter.

**File → Export file list as CSV/JSON** exports selected items and all contents of selected folders, or the matching listing records when nothing is selected. CSV protects formula-like text; JSON keeps exact names. Export cannot overwrite the source archive or its known volumes. **Edit** offers name/path copying; **File** can reveal the archive in Finder.

The header provides file-type filters. **More** opens advanced tools and optional file details. Name and size columns are shown by default; right-click the column header to add other columns. The workspace includes recent archives, Quick Look (Space / ⌘Y), a serial extraction/integrity-test queue (⇧⌘B), local activity history, background listing, and guarded staged extraction. Add/delete operate on a copy before replacing the original archive. Files stay local.

```sh
./fetch-tools.sh
./build.sh
open "build/MacRAR Plus.app"
./test.sh
./package.sh
```

Apple Silicon, macOS 13+. The local build is ad-hoc signed, not Developer ID signed or notarized. `release.sh` requires your own Apple signing credentials. Bundled RAR creation follows RARLAB trial/license terms; ZIP, 7z and TAR use the free 7-Zip engine. Engine licenses and the source license ship in the application.

Single-volume ZIPs with supported Unix symlinks open read-only. A selected link must be unencrypted and point directly to a regular file in the same selection using a relative path. Files are verified before links are recreated. Extract Here and Extract To keep selections containing links in a new archive-named folder, adding a number if needed. For drag and drop or repacking, choose ordinary files only. Absolute paths, escapes, dangling links, link chains, directory links and hard links remain unsupported.

Staged extraction keeps failed engine output private. Failed multi-file transfers reclaim unchanged outputs and restore destination backups. If an external edit or filesystem error prevents rollback, recovery copies are retained and their location is reported. Archive modification needs disk space for a copy. Split archives are read-only. RAR4 creation is unavailable with the bundled RAR7 engine. RAR4 reading remains supported.

![MacRAR Plus](docs/plus/Workspace.png)

![MacRAR Plus — Compression](docs/plus/Compression.png)
