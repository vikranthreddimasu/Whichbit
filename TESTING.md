# Whichbit verification

Tested on Apple silicon with 24 GB of memory, macOS 27.2.1, Swift 6.4.4, Ollama 0.40.26 and Qwen3 4B.

- The initial 1.0 suite passed 10 of 10 tests. The model read the five fictional field documents and answered the rain-gauge question with the correct 12 mm measurement and citation [1]. It also generated three usable multiple-choice questions and a three-section briefing. Local generations vary across runs.
- Automated checks cover Markdown file import, static HTML extraction, overlapping passages and source selection, ranking, citation bounds, malformed data and invalid quiz choices, CSV formula handling, atomic save and reload, chat archives and corrupted-file isolation.
- The PDF test generated one page per slide and read the text and source line back with PDFKit. It also exported a long note across multiple pages and verified the count of 3,000 repeated phrases and the final words after line wrapping.
- In the running development app, tested the bundled server, a question and its original passage sheet, the source reader, search, quiz generation and scoring, the Studio inspector and both appearances. The preview was left available during release packaging. The release executable is optimized and was signed separately. The copy in the user Applications directory passed strict codesign verification.
- The live test server used Metal outside the coding sandbox because the sandbox could not allocate Metal buffers. The test server was shut down afterward. The packaged app manages its own service when needed.
- Manual coverage did not include every format or language, every OCR input, voice playback quality, an older macOS or a clean second Mac. No notarization or external distribution was performed.

## Interface checks

The expanded suite adds navigation, isolation of notebook drafts and opt-in rendering of the SwiftUI workspace using AppKit. The rendering test writes light and dark PNGs to a local folder. It checks that images can be produced. Visual review is manual.

```sh
WHICHBIT_SNAPSHOTS="$PWD/.local/screens" scripts/swift test --filter workspaceSnapshots
```

- Live review used a temporary library and the sample notebook in both appearances. Checks included model selection, Settings, adding text, source highlighting, search, opening cards, revealing answers and following citations.
- Keyboard checks covered opening Settings, returning with Escape, choosing a link import with the arrow keys and Return, and dismissing search followed by the editor with two separate Escape presses.
- The full suite passed 13 tests with both optional flags enabled. Local Qwen3 4B returned the 12 millimeter measurement with reference [1], three questions and a three-part brief.
- Render checks use desktop window sizes from 965 × 620 to 1270 × 700. The fixtures simulate model availability and activity. They do not measure animation timing, speech quality or screen reader behavior.

## Adaptive layouts and the visual gallery

With both opt-in flags enabled, the suite runs 17 tests. The reading panel test checks that citation selection is confined to the relevant chat turn, selection stays in range, opening a different task restores adaptive sizing, the chat keeps space as the panel grows, and Escape steps back through link import.

The visual suite captures 53 SwiftUI states per appearance. It uses isolated AppKit windows from 965 × 620 through 1920 × 1080, including expanded and resized readers. The generated content fixtures reuse fictional sample material to exercise layout. The live model test independently requests an answer, quiz and briefing from Qwen3 4B.

```sh
scripts/package
WHICHBIT_SNAPSHOTS="$PWD/.local/whichbit" scripts/swift test --filter workspaceSnapshots
python3 scripts/gallery.py .local/whichbit dist/Review
```

Live review used temporary development builds with an isolated notebook library. Checks included changing appearance, following a saved flashcard into its cited passage, switching excerpts and returning, validating an invalid link without sending it, stepping out of the link popover, expanding a source and restoring split view. The automation driver could not drag the divider. The accessibility increment action was exercised separately and resized layouts were rendered from explicit widths.


## Full-screen regression

The 1.2.2 run passed all 15 tests. The toolbar test posts full-screen notifications to an AppKit window with a title bar, checks toolbar removal and restoration twice, and checks that the observer detaches. The 94 gallery images are rendered fixtures. They cannot show macOS drawing a toolbar over the app.

Separately, the live check entered a native 1920 × 1080 full-screen Space with a sample notebook, opened and closed Studio, changed appearance, hid the sidebar and returned to a normal window. Check both appearances with the pointer away from the menu bar. On exit, the sidebar button must clear the native window controls.

## Whichbit 1.3.0 workspace

The chat test checks the sidebar width at 1920 points, opening a fresh chat with an unsent draft, updating suggestions when a source is deselected, archiving an existing conversation and requesting focus. The gallery includes long titles, no selected sources, both notebook switcher positions, suggestions and a multiline draft.

In the running app with a temporary library, I checked both appearances, source selection, Studio and opening the notebook switcher from the welcome question. I entered a two-line draft, opened the model picker and verified that both lines remained visible and intact after dismissal.

## Whichbit 1.3.1 reading history

The reading history test follows a source search into a saved item, returns to the conversation, then walks forward to the selected citation. It also checks branching, deleted sources, draft preservation, an open import editor and switching notebooks.

All 17 tests passed with screenshots and local Qwen3 4B enabled. I checked the installed release in a regular window and in a native 1920 × 1080 full-screen Space. In full screen I searched for “gauges” in The fog belt, opened Canopy to forest floor, clicked Back and verified that “gauges” returned. ⌘] reopened the flashcards. Escape returned to the notebook with all five sources selected.

## Whichbit 1.4.0 settings and local models

The model lifecycle check opts into a real registry request. It starts a separate bundled Ollama on a random loopback port with a new temporary model directory. It cancels a request at launch, retries the download of `smollm2:135m` (about 271 MB), checks automatic selection, verifies the temporary manifest, removes the model, and checks that the isolated library is empty. The process and test directory are cleaned up on exit.

```sh
WHICHBIT_PULL_TEST="$PWD/.local/ollama/ollama" scripts/swift test --filter modelLifecycle
```

The interface suite now includes first model selection, a simulated transfer, retry, success, installed models and chat preferences across both appearances. Tests also cover settings filtering, escaping a search, persisted chat style, tag parsing and memory-based recommendations. The live chat test asks for the same measurement using default and brief bulleted answers. It checks the value and citations because a model may vary the wording or layout.

The 1.4.0 verification ran 20 tests together, including AppKit captures and live Qwen3 generation, and ran the opted-in download test separately. All passed. The brief bullets setting yielded one cited bullet with the correct 12 mm measurement. The same run generated three quiz questions and three sections in a briefing.

## Whichbit 1.5.0 model library

`WHICHBIT_DIRECTORY=1 scripts/swift test --filter liveDirectory` fetches the public index and five sets of version metadata without pulling model weights. The opt-in model lifecycle test also resolves its tag from that directory before downloading it. The full 24-test run passed with the live directory, temporary model store, Qwen3 chat, Studio generation and AppKit rendering enabled. The index returned 286 families during the run. Counts and listed sizes can change.

The visual fixtures cover browsing, task search, choosing a size and the large-model warning. They use sample listings for repeatable images. The fit labels have unit coverage for memory, context and disk constraints. They are estimates, and individual models have not been benchmarked across different Macs.

## Whichbit 1.5.1 guided model choice

Run `scripts/swift test --filter guidedChoice` for task preferences, installed aliases, disk space and context limits. In Settings → Local models, change tasks without pressing Download and verify that the active model stays unchanged. Check Manage model when the only installed model matches. Browse the library, filter, select Help me choose, then reopen the library and verify the filter remains. The setup, installed and compare captures cover both appearances.

## Whichbit 1.6.0

The Apple silicon release was checked with the live Ollama directory, a dedicated local Ollama server, chat, Studio, and light and dark AppKit captures. The separate model lifecycle download was skipped for this release. CI runs the offline suite. The APFS disk image passed verification, including strict signature checks of the mounted app and the Applications symlink. The build is ad hoc signed. Testing an existing Mac installation does not cover a quarantined download on a clean Mac.

## Whichbit 1.7.0

The first-run tests cover fresh and interrupted setup, preferences, upgrades, installed aliases, missing disk space, and capacity estimates across 8–128 GB and 4K–32K contexts. The website capture command in [website/README.md](website/README.md) also renders first-run, comparison and progress states in light and dark modes. The live directory returned 286 families and included all five guided tags. Cancel, retry and removal passed in a temporary model store.

On a 24 GB M5 Pro with Ollama 0.40.26, the live test ran separately with Gemma 4 12B (MLX, c7597fc90b86) and GPT-OSS 20B (f38aa0c53da5). Both cited the original 12 mm reading, honored a brief bullet instruction and produced three usable quiz questions and three briefing sections. Both compared fictional 12 mm and 7 mm readings with references to both sources and acknowledged the missing August data. Gemma cited each measurement inline. GPT-OSS grouped both citations after the comparison. These are functional checks on one machine, not a comparative quality benchmark.

The disk image passed verification, including its mounted app signature, Applications link and SHA-256 checksum. The release remains ad hoc signed and unnotarized.
