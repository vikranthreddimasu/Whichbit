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

- Run `WHICHBIT_SCROLL=1 scripts/swift test -c release --filter scrollLongConversation` on an idle Mac. It scrolls a hidden 500-turn conversation up, down and up again in 360 steps per pass. Compare the first pass and the return passes on the same Mac with the same keyboard and accessibility settings. Each step includes a run-loop yield and layout. The timings exclude display presentation and trackpad input.
- Run `WHICHBIT_REPLAY=1 scripts/swift test -c release --filter replayConversation` for a 30-second replay over 500 prior turns. The timer covers state update, yielding, layout and caching a full window bitmap. It excludes display presentation. Inspect the physical window separately for selection, reading position and hitches.
- Run `WHICHBIT_BENCHMARK=1 scripts/swift test -c release --filter largeNotebookWorkflows` for source search and actual atomic writes and reloads at 50, 200 and 500 turns. The fixture is synthetic. Record file sizes with times.
- Run `scripts/swift test --filter headerOverScanAndNativeText` to check a digital heading over a raster body, a native text page and a blank page. The body fact must survive extraction. This exercises Vision on the host.
- Test an upgraded copy and a fresh notebook. Open a deck, advance, reveal, leave and reopen. Check **Use as source**, follow **Derived from**, then cancel deletion. Check that an explicit reset clears quiz progress. Test playback pause, departure, resume, natural completion and rewind with installed voices.
- Before public distribution, check VoiceOver announcements, keyboard-only traversal, focus after closing menus, selection through the final packet, real save panels, memory pressure, low disk and signed first launch. Record hardware, system version and appearance. The opt-in tests cannot certify these checks.

### Display, focus and evidence checks

**Both display commands below bring a window to the front.** Reserve them for an idle desktop. Leave `WHICHBIT_DISPLAY` unset for background work. For a window-free regression check, run `scripts/swift test --filter transcriptIgnoresPackets`. It verifies that streaming text does not invalidate the row collection and that pending, interrupted and committed answers share a single identity.

Run `WHICHBIT_REPLAY=1 WHICHBIT_DISPLAY=1 scripts/swift test -c release --filter replayConversation` with an active Mac display. A temporary window shows a synthetic conversation. This mode skips per-update bitmap capture and logs layout times separately from main-run-loop display link intervals. A display callback is an opportunity to draw. It cannot establish the exact instant a token reached the panel. Record the display refresh setting and other active profiling jobs before comparing runs.

Run `WHICHBIT_DISPLAY=1 WHICHBIT_INTERACTIONS=1 scripts/swift test -c release --filter visibleInteractionProfile` on an active desktop. The test opens a 965 × 672 window with a temporary notebook, opens Studio, streams 160 synthetic updates and exercises four cycles of Sources, Settings and Quick Find. Each PROFILE line gives the callback count, p95 and maximum interval in milliseconds and counts of intervals at least 50 and 100 ms. The stream phase includes Studio opening and answer completion. Each navigation phase includes opening and closing. This drives the workspace actions directly, so check keyboard focus and text selection in the app separately.

For an installed model, start the local Ollama test server on port 11486 and add `WHICHBIT_PROFILE_MODEL=gemma4:12b` to that command. Compare repeated runs with the same model availability and power conditions. Keep bitmap capture and other benchmarks separate. Model output length varies, and a single maximum is especially sensitive to other processes. Treat these as diagnostics, not pass/fail thresholds.

Run `WHICHBIT_GROUNDING=1 scripts/swift test -c release --filter groundingValidation` with the local model server on port 11486. Review the printed answers against the fictional logs. North counted 37, fog stopped the survey at 04:10, and there was no September count. South counted 21 and Mira led the team. Neither source reports temperature. Check the citation beside each claim and read the Spanish response. The automated assertions check only a subset of these requirements.

For native regression testing, start with a disposable library and a local model.

1. Focus the composer, open Quick Find with ⌘K and dismiss it with Escape. Type immediately. Repeat with the on-screen dismiss button. An open source reader should keep its place.
2. Finish one cited turn. Send a longer question, wait for visible prose, then press ⌘. Check that Stopped, Retry, Copy and Discard appear without leaving the chat. The earlier turn should retain its Passages button. Repeat during model preparation and after Retry.
3. Scroll away during generation, toggle Sources and let the answer finish. Check the same passage stays visible and Jump to latest returns to the bottom. Repeat with a text selection. Inspect VoiceOver separately from the macOS accessibility tree.
4. Restore a test notebook with ⇧⌘O and export a different copy with ⇧⌘E. Check the new notebook ID and compare saved work. Exercise Cancel in the save panel. From Studio, export PDF, Markdown and CSV, then open or parse the actual files.

### Local validation record for the research workflow changes

On a 24 GB M5 Pro running macOS 27.2.1, the optimized suite executed 63 cases with the benchmark, scan and visible replay flags. Separate runs exercised all seven other cases, including the live directory, temporary model lifecycle, grounded chat, bilingual evidence, all 11 Studio formats, full-screen toolbar and 134 light/dark renders. These runs used fictional notebooks. The live model was Gemma 4 12B. Capture count measures coverage of states, not visual approval of every pixel.

- In the earlier 30-second visible replay, 3,575 display callbacks had a 13.83 ms p95 gap and a 39.21 ms maximum. The 180 scripted updates had 15.24 ms p95 elapsed time through yield and layout. No callback gap exceeded 100 ms.
- A separate 55-second Animation Hitches trace of the debug app with live inference and navigation, before the final chat fixes, reported 43 potentially expensive updates and four main-thread intervals over 100 ms (102, 106, 116 and 150 ms). This remains a performance finding. Repeat the same live trace in an isolated optimized build before attributing those delays to a particular view or declaring them fixed.
- A separate 42-sample process run observed peak CPU of 41% for Whichbit and 61.9% for the local model runner. These are process samples, not whole-system energy measurements. Power Profiler rejected this macOS target.
- Verified the restored copy had a distinct notebook ID and identical outputs. PDFKit found the last chapter, CSV contained the header and all three entries, and Markdown contained all three chapters. The narrator accepted pause, resume after departure, speed adjustment and rewind, and returned to Play after completion.
- Reproduced and retested lost focus after Quick Find and a stopped answer whose recovery controls appeared only after navigation. Tested interruption before text, during writing, after Retry and with a prior cited turn. Double-clicking while the answer grew detached the viewport. Paragraph four stayed at the same vertical position through completion, and Jump to latest returned to the bottom.

Open checks include full VoiceOver speech and keyboard traversal, uninterrupted selection across arbitrary Markdown changes and resizing, actual low-memory and low-disk conditions, 8 GB hardware, energy use and Developer ID distribution. A tiny index budget and explicit eviction exercise the fallback path without forcing system-wide memory pressure.

### Streaming performance follow-up

The comparison used the same Mac and optimized test harness against the implementation at c4574a0 and the streaming changes. In a paired 500-turn replay at roughly 120 callbacks per second, p95 callback intervals went from 10.78 to 8.69 ms and maxima from 47.33 to 23.86 ms. The p95 time through yield and layout went from 16.89 to 14.12 ms. Neither run exceeded 100 ms. These measurements preceded the final extraction of the row collection for unit testing.

In the synthetic interaction run, the mean of four drawer-cycle p95 intervals fell from 20.89 to 12.08 ms. Stream p95 was essentially unchanged at 10.32 and 10.37 ms. Settings maxima were 54.73 and 56.82 ms. The first Quick Find opening took a longer callback interval on the new build (151 vs 102 ms). Subsequent openings peaked below 29 ms on both. A separate main-thread sample during a slow opening showed AppKit initializing the text input context and loading Writing Tools. No keyboard or accessibility features were disabled.

Live Gemma 4 12B runs still showed outliers, including 135 ms during the Studio/stream phase and 124 ms on first search. A repeat reached 218 and 370 ms respectively. Callback cadence varied between roughly 60 and 120 Hz across trials, including the repeat with the model unloaded. These results do not establish a general latency improvement for Settings or cold input. The native app kept the latest paragraph visible through a Sources resize and completion, and restored composer focus after Quick Find and Settings.

### Background validation of intermittent delays

Run `WHICHBIT_BENCHMARK=1 scripts/swift test -c release --filter paragraphPreparationBenchmark` for a window-free comparison. The fixture appends 600 updates, retains the previous snapshot while preparing the next one, and checks paragraph counts, exact text and final boundaries. Five optimized runs on the same M5 Pro had median total preparation times of 57.45 ms for full splitting and 0.55 ms for incremental splitting. These are cumulative CPU-side preparation timings measured with a wall clock. They exclude inference, SwiftUI layout and presentation.

The background suites also check split separators, Unicode, title ordering, cancellation, destination changes and interrupted answers. A separate temporary loopback fixture exercised the compiled Ollama client against normal, token-limited, truncated, error, empty and structured responses. It used synthetic text only.

The desktop app now asks AppKit for its current input context during a quiet period after launch. It leaves focus unchanged and skips preparation during active work or recent input. AppKit initialization still runs on the main thread. An early shortcut can still pay that cost. The isolated Root benchmark bypasses app launch, so it cannot verify this change. The earlier live timing results above predate this follow-up. Cold launch, first search and real-model display intervals remain unmeasured on this revision.
