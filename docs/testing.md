# Testing Whichbit

Run `scripts/swift test` on macOS. The tests cover migration, draft isolation, chat order, pinning, search, source selection, citation navigation, settings, model selection, document handling and exports. Integration tests are opt-in.

## Architecture regression checks

Run the optimized synthetic benchmark separately for repeatable timings.

```sh
WHICHBIT_BENCHMARK=1 scripts/swift test -c release --filter architectureBenchmark
```

It reports build cost, lexical ranking, warm p95 across 30 queries, test process peak resident memory, opening and searching 32 notebooks, a pair of imports and storage growth with 50 cited turns and 50 Studio items. The timing excludes model inference. Compare like hardware and build settings. Timing results in CI are diagnostic. The parity suite checks retrieved text and order, including selected sources, renamed sources, mixed scripts, noisy text, oversize fallback and PDF extraction. Launch with `WHICHBIT_DISABLE_INDEX=1` for uncached retrieval without a data migration.

## Visual review

```sh
WHICHBIT_SNAPSHOTS="$PWD/.local/project-shots" scripts/swift test
python3 scripts/gallery.py .local/project-shots dist/Interaction-review
```

Open the generated index. The suite renders 66 states in each appearance at sizes from compact to full desktop. The large notebook has 1,005 sources. A separate search test uses 32 notebooks, 384 conversations and 2,560 short sources. This checks correctness, not performance on large PDFs.

In a disposable library, open a reader, leave a draft, then open another chat’s menu. Press Return to rename, cancel, then use Down and Return to pin and unpin. Confirm the original reader and draft remain. Repeat with a chat in another notebook. Check pinned and unpinned title alignment, expand folders without switching notebooks, and cycle chats in sidebar order. Test short and tall windows with both panels, keyboard focus, Reduce Motion and VoiceOver.

## Optional integrations

Run `scripts/package` once to fetch the pinned runtime. Start it in a separate terminal with a local model installed.

```sh
OLLAMA_HOST=127.0.0.1:11486 OLLAMA_NO_CLOUD=1 .local/ollama/ollama serve
```

From the repository root, run the integration test for an installed model.

```sh
WHICHBIT_LIVE=1 WHICHBIT_TEST_MODEL=gemma4:12b scripts/swift test --filter live
```

Use `gpt-oss:20b` for the comparison model. Run `WHICHBIT_DIRECTORY=1 scripts/swift test --filter liveDirectory` to check the public Ollama directory. Use fictional data.

Gemma 4 12B and GPT-OSS 20B previously passed the live model test on a 24 GB M5 Pro with Ollama 0.40.26. Interface tests use prepared responses in a temporary library. The [website captures](../website/README.md) render the actual SwiftUI workspace with fictional content.

## Distribution

Run `scripts/distribute` and check the mounted image, signature, version, application link and SHA-256 file. Repeat the checks on the public download. See the [release guide](releasing.md).

## Local implementation results

The optimized benchmark on an Apple M5 Pro using the 1.8.2 codebase produced the following timings on fictional, repetitive English text. These are individual measurements unless a percentile is specified.

| Measurement | Result |
| --- | ---: |
| Build index and rank the first question on 7.81 MB | 468.4 ms |
| Reference ranking with passages already split | 414.7 ms |
| Warm lexical p95 across 30 queries | 4.1 ms |
| Test process peak RSS before and after cold indexing | 47.2 MB and 60.4 MB |
| Load 32 full notebooks | 19.1 ms |
| List files and load one notebook | 0.9 ms |
| Search 31 inactive title summaries | 1.9 ms |
| Scan 31 inactive notebooks for absent text, excluding debounce | 114.0 ms |
| Read two text files sequentially and with two workers | 76.3 ms and 52.8 ms |

The cold query includes splitting and building features. Indexing shifts work to first use. The memory figures are process high-water marks in the test runner. They are not a bound on total application memory. Library measurements exclude rendering and model startup. The import fixture did not exercise OCR. No installed model was available for live answer quality or first-token measurements.

The 7.81 MB notebook grew to 8.94 MB with 50 repeated-evidence turns and 50 Studio outputs, and 8.99 MB with varied evidence. The test did not justify replacing v1 JSON or interning excerpts. Keep checking these costs with larger histories. The title-first search and bounded scans met the synthetic target without a second persistent copy of the source text.

## Research workflow regression checks

Run `scripts/swift test --filter WorkflowTests` for isolated tests covering recovery, routing, cancellation, duplicate extraction and scoped search. No model is needed for the default suite.

For a local benchmark, point `WHICHBIT_SCAN_FIXTURE` at a directory containing a synthetic eight-page image-only Scan.pdf and short Orchid.txt. Run `scripts/swift test -c release --filter measureTimeToFirstSource`. It prints first source publication, completion and repeat-import timings. Set `WHICHBIT_SCAN_RUNS=30` for 30 pairs. The two-worker fixture runs both input orders and submits a synthetic answer against the ready text. It checks saved evidence, source order and extraction count. Use a scan slow enough to overlap the text import. Compare identical fixtures, recording cold runs separately. These timings exclude screen painting.

With a local server on port 11486 as described above, run `WHICHBIT_LIVE_STUDIO=1 scripts/swift test -c release --filter liveStudioWorkflows`. This exercises all generation formats against the fictional notebook, including output decoding and PDF, Markdown and CSV rendering. It does not exercise an export dialog or assess factual quality.

Use Instruments Points of Interest with subsystem studio.folio.localnotebook and category Research. Compare Import, Extract, OCR, Source ready, Rank sources, Context ready, First content, Stream visible, Result published and Persist notebook. Stream visible is a SwiftUI appearance marker. Check actual display and stalls separately using a frame capture. Signposts use static stage names only.

Exercise scrolling up, text selection and Jump to latest while a long answer streams. Switch to another chat and check its Send control cannot stop the original answer. Verify navigation to the named job, A failing while typing B, clean quit and forced restart. Test VoiceOver, full keyboard access, increased contrast and reduced motion in compact, expanded and full-screen layouts. Test failed writes with a disposable library only.

### Workload checks

- Run `WHICHBIT_REPLAY=1 scripts/swift test -c release --filter replayConversation` for a 30-second replay over 500 prior turns. The timer covers state update, yielding, layout and caching a full window bitmap. It excludes display presentation. Inspect the physical window separately for selection, reading position and hitches.
- Run `WHICHBIT_BENCHMARK=1 scripts/swift test -c release --filter largeNotebookWorkflows` for source search and actual atomic writes and reloads at 50, 200 and 500 turns. The fixture is synthetic. Record file sizes with times.
- Run `scripts/swift test --filter headerOverScanAndNativeText` to check a digital heading over a raster body, a native text page and a blank page. The body fact must survive extraction. This exercises Vision on the host.
- Test an upgraded copy and a fresh notebook. Open a deck, advance, reveal, leave and reopen. Check **Use as source**, follow **Derived from**, then cancel deletion. Check that an explicit reset clears quiz progress. Test playback pause, departure, resume, natural completion and rewind with installed voices.
- Before public distribution, check VoiceOver announcements, keyboard-only traversal, focus after closing menus, selection through the final packet, real save panels, memory pressure, low disk and signed first launch. Record hardware, system version and appearance. The opt-in tests cannot certify these checks.
