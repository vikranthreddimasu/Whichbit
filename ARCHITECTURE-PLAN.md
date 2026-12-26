# Whichbit architecture plan

This design review records the 1.8.1 baseline at `7010445`. The 1.9.0 implementation builds on the reorganized 1.8.2 codebase. See the [current architecture](docs/architecture.md) for what shipped and [testing](docs/testing.md) for measurements and limitations.

## Decision

Keep one native Mac app, local Ollama, the shared chat and Studio pipeline, and portable version 1 notebooks. Move repeated text processing to import or first use. Make the cost of opening the workspace depend mainly on the active notebook. Give each long-running operation a destination so the user can navigate safely while it runs.

Start with a bounded in-memory passage index. Ship it independently of storage changes. Defer a database migration, persistent embeddings and additional model processes until measurements justify their cost.

## What we measured

Optimized Swift 6 build on an Apple M5 Pro. Five samples per operation, median milliseconds rounded to whole numbers. Isolated copies of the production model, library, search and retrieval functions ran against four temporary notebooks of equal size. Each source was one page with 16,000 repetitions of a short English field observation including its station number. No personal notebooks were used.

| Operation | 0.98 MB per book | 7.81 MB per book |
|---|---:|---:|
| Open all four files with warm filesystem cache | 2 | 17 |
| Change one pin and atomically save one book, including mapped size check | 1 | 11 |
| Search all four for absent text, excluding debounce | 13 | 108 |
| Split one book into passages | 4 | 31 |
| Current lexical ranking on prepared passages | 51 | 410 |
| Prototype build of per-passage term counts | 51 | 440 |
| Prototype lexical ranking with cached counts | <1 | 3 |

These are the paired prototype run results. The initial independent run measured 406 ms for large-book ranking. The prototype replaced tokenization with per-passage frequency and length lookups, keeping title weight, selection order, scoring and diversity logic. For “July fog” with a 10,984-character budget and overview off, both paths returned the same eight ordered evidence records from 6,360 passages. A cold build plus query cost more than ranking once. With two queries over unchanged passages, the measured medians imply about 446 ms versus 820 ms for lexical work alone.

Repetitive vocabulary favors a small cache. Results exclude semantic reranking, Ollama, OCR, SwiftUI and cold app launch. Memory use, live answer speed and general retrieval quality remain unmeasured. The standard suite passed 33 tests. Live model, directory and visual integrations were not exercised.

## Proposed ownership

| Owner | Responsibility |
|---|---|
| SwiftUI and main-actor Desk | Active IDs, visible data, navigation, drafts and progress. Route edits through explicit operations. |
| NotebookStore | Serialize revisions per notebook, own atomic files, backups, restore, Trash and save errors. Publish lightweight sidebar summaries. |
| Import pipeline | Extract and validate documents, commit successful sources, then request indexing. |
| PassageIndex | Own rebuildable per-source text features. Serve selected-source queries to both chat and Studio. |
| Search service | Serve titles first and stream matching content with notebook and destination IDs. |
| Generation coordinator | Capture immutable request inputs, assemble context, stream through Ollama, validate and commit to the original destination. |
| Engine and model directory | Manage runtime availability, transfers and cached public listings separately from notebook data. |

Use Swift types within the existing target. Keep expensive computation outside the main actor and outside the store's serialized write path. Indexes are disposable. Source pages, drafts, answers, notes and their exact evidence are durable.

## Delivery sequence

### 1. Make repeat questions cheaper

[Retrieval.swift](https://github.com/vikranthreddimasu/Whichbit/blob/7010445/Sources/Whichbit/Retrieval.swift#L28) tokenizes every passage for every question. The semantic stage already limits itself to 80 candidates. [Library.swift](https://github.com/vikranthreddimasu/Whichbit/blob/7010445/Sources/Whichbit/Library.swift#L525) uses this path for chat and Studio.

- Extract the current ranker as a reference test. Cache passage boundaries, page locations, lengths and compact term frequencies by notebook ID, source ID, content revision and tokenizer/chunker version. Compute the revision once on ingest or load. Keep title terms separate so renaming updates scoring and new citations without splitting pages again.
- Build lazily on first use or at low priority after import. Share in-flight builds. Check cancellation between pages and batches. Publish only current revisions. Evict inactive entries under a byte budget and memory pressure. Restore creates a fresh namespace even when source IDs repeat.
- Filter by selected IDs before calculating document frequencies and average lengths. Preserve title weighting, stable ties, overview diversity, single-source asks and the existing semantic pass. Materialize exact evidence only for winners. Keep a fallback to the current path on cache failure.
- Start with the measured simple cache. Add inverted postings only if scanning cached counts misses the target on diverse documents. Measure memory before retaining vectors or persisting derived text.

**Release gate** — Proposed warm lexical p95 below 50 ms on the large fixture over 30 varied queries. Require identical ordered excerpts on deterministic parity cases, including no lexical hits, source toggles, rename, removal, restore and overview. Record cold cost, peak resident memory and actual send-to-first-token time separately. Test mixed-language prose, tables, OCR noise and long PDFs before enabling by default.

### 2. Make edits durable and navigation independent

[Library.swift](https://github.com/vikranthreddimasu/Whichbit/blob/7010445/Sources/Whichbit/Library.swift#L381) queues entire snapshots, synchronously waits for inactive edits and uses a global save revision. [Navigation.swift](https://github.com/vikranthreddimasu/Whichbit/blob/7010445/Sources/Whichbit/Navigation.swift#L107) saves each source toggle. A single pin rewrote 7.81 MB in the large fixture. A slow save is not necessarily a UI stall because ordinary saves already run in the background.

- Keep atomic JSON initially. Allow one in-flight write and one latest pending snapshot per book. Coalesce rapid selection edits for roughly 200 ms. Record errors and acknowledgments by book and revision. Await persistence before destructive operations, export of the latest state and termination. Prevent queued writes from recreating trashed notebooks.
- Replace synchronous inactive edits with store operations. Preserve the open reader and draft. Checkpoint successful batch imports and recover submitted prompts if generation is interrupted. Use the app termination lifecycle to finish pending writes or surface failure before exit.
- [Desk.run](https://github.com/vikranthreddimasu/Whichbit/blob/7010445/Sources/Whichbit/Library.swift#L475) currently gates unrelated actions, and completion appends to the active book. Before relaxing that guard, bind each job to notebook, chat or Studio destination, request ID, source revisions, model and settings. Commit by ID, ignore cancelled or superseded completions and never resurrect deleted destinations. Keep one local inference slot. Permit reading and switching while it runs.

**Release gate** — Simulate delayed writes, disk failure, 100 toggles, quit during import, cancellation, retry, switching chats and deletion mid-stream. Reopen and compare drafts, selections, citations and outputs. No cross-chat writes or lost acknowledged edits. Measure write count and bytes.

### 3. Scale the library and search together

[Library.open](https://github.com/vikranthreddimasu/Whichbit/blob/7010445/Sources/Whichbit/Library.swift#L17) decodes every notebook during Desk initialization. [Quick Find](https://github.com/vikranthreddimasu/Whichbit/blob/7010445/Sources/Whichbit/Navigation.swift#L328) already debounces and cancels background work. Its full scan took 108 ms after the 100 ms debounce on 31 MB of synthetic data.

- Introduce a rebuildable catalog of notebook and chat IDs, titles, pins, dates, counts and file revisions. Load the last active notebook first. Reconcile missing, changed or unreadable files in the background, preserving originals and reporting skipped files. Bound the number of inactive books in memory.
- Return title hits immediately. Page body results while retaining all matches and keyboard navigation. Merge unsaved active drafts. Preserve localized substring behavior, including short queries and partial words. A retrieval word index alone would miss these. Fall back to cancellable scans for uncovered cases and validate any candidate filter against the original search.
- Benchmark a cold library of 32 books with substantial text, including inactive edits and searches. If streaming unopened files is too slow, add a disposable local search index with revision checks and removal on deletion. Avoid storing extra copies of personal text without accounting for disk use and cleanup.

**Release gate** — No full-library decode on a warm catalog launch. Compare first usable frame and memory against the same baseline. Target first title results within 100 ms and first body page within 250 ms on the 31 MB fixture. Preserve all 2,560 matches in the existing search test.

### 4. Improve evidence quality and import throughput

- [Retrieval](https://github.com/vikranthreddimasu/Whichbit/blob/7010445/Sources/Whichbit/Retrieval.swift#L85) estimates density from three passages while [Ollama](https://github.com/vikranthreddimasu/Whichbit/blob/7010445/Sources/Whichbit/Ollama.swift#L145) separately adds instructions, history and an output allowance. Use one context planner that reserves those costs first, estimates each passage conservatively and records actual prompt usage when available. Number passages after final trimming. For broad summaries, report how many selected sources reached the model.
- Track recall of labeled supporting passages, numerical claim support, unanswered questions, contradictory sources and invalid citations. Keep citation navigation distinct from claim verification. Compare the same model and settings across versions. Preserve Studio's shared schema with format-specific checks for quiz choices, timeline dates and table rows.
- [Import.swift](https://github.com/vikranthreddimasu/Whichbit/blob/7010445/Sources/Whichbit/Import.swift#L29) performs OCR per page and accumulates web data byte by byte. Use bounded response chunks, enforce the download and extracted-text limits progressively, and compare page fingerprints before exact duplicate checks. Trial two lightweight file workers with one OCR slot. Keep deterministic order and reduce concurrency if memory or inference suffers.

**Release gate** — Use fixed fictional fixtures for comparison, missing answers, dense mixed-language pages and interrupted imports. Record throughput, peak memory, cancellation latency and time to first usable source. Keep live Ollama evaluations opt-in.

### 5. Revisit storage and distribution only with evidence

Run 50 cited turns plus Studio outputs on repeated and diverse sources. If snapshots dominate size, intern immutable excerpts within a notebook while preserving historical title, location, exact truncated text and citation order. Never resolve old citations exclusively through live sources. If sustained writes still block work, prototype transactional local storage behind NotebookStore. Compare against coalesced JSON before adopting it.

For any durable format change, migrate a copy, verify IDs, drafts, chat order, citation navigation after source deletion, Markdown, CSV, PDF and portable v1 backup round trips. Keep originals until verification succeeds. Roll back by exporting current edits to v1 before reverting the reader. A cache rebuild must never require a notebook migration.

Keep the static website and separate public model catalog. Preserve loopback inference, remote-model filtering and offline directory fallback. Add release checks for version consistency across the app, site and download links, bundled runtime identity and installer checksums. Use the existing [notarization workflow](docs/releasing.md) when signing credentials are available. No site or runtime rewrite is needed for this plan.

## First implementation slice

Land a repeatable benchmark and parity suite, then the in-memory cache behind a switch. Compare cold and warm queries, memory and time to first token on the same Mac. Disable the cache if quality changes or memory pressure offsets the gain. This slice requires no notebook migration and can ship before the remaining work.
