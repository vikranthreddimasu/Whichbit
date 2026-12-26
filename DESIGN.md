# Whichbit | Product scope

Google renamed NotebookLM [Gemini Notebook](https://blog.google/innovation-and-ai/products/gemini-notebook/notebooklm-gemini-notebook/). Its [notebook guide](https://support.google.com/gemininotebook/answer/16206563?hl=en) describes selectable sources, chat, notes, reports, mind maps, tables, slide decks, audio, video, infographics, quizzes, flashcards and sharing.

For an individual Mac user, a complete local workflow means

- Start with a useful example or an empty notebook. Connect to existing local Ollama or launch a bundled sidecar. Show real model availability, progress, retries and cancellation.
- Import text, Markdown, web pages, PDFs, images and rich documents. Extract text locally, use OCR when needed, keep snapshots, choose evidence, search and inspect passages.
- Ask follow-up questions, stream answers, inspect numbered excerpts, retain history, turn answers into editable notes and reuse notes as sources.
- Produce customized briefs, study guides, FAQs, timelines, comparison tables, interactive cards, quizzes, topic maps, slides and spoken overviews. Save, revisit and export results.
- Preserve work across launches, support notebook backups, light and dark appearances, window resizing, keyboard actions and accessible controls.

## Choices

SwiftUI and AppKit give native file panels, drag and drop, menus, text selection and speech. PDFKit and Vision keep extraction on the Mac. Use atomic versioned notebook snapshots for portability and isolation. Use ranked passage retrieval with diversity across sources plus optional local embeddings. Full-context prompting alone breaks down quickly on small Macs. Retain exact excerpt snapshots for provenance. A citation identifies evidence to check, never a guarantee that the model understood it.

Use [Ollama chat](https://docs.ollama.com/api/chat), [structured generation](https://docs.ollama.com/capabilities/structured-outputs) and [pull](https://docs.ollama.com/api/pull). Keep inference on loopback and reject remote tags. Prefer local speech and native interactive views over another large generative media model. Exchange files instead of operating accounts or a collaboration service. Cloud discovery, sync, Google integrations, executing model-written code, generated films and hosted collaboration are outside this local edition.

## Interaction design

I used the [Codex Mac app overview](https://openai.com/index/introducing-the-codex-app/), [keyboard commands](https://developers.openai.com/codex/app/commands/) and [settings reference](https://learn.chatgpt.com/docs/reference/settings) as design references. Whichbit keeps the notebook as the central workspace. The location of a control indicates what it changes.

- Each notebook owns its sources, selection and saved work. Each chat has its own turns and draft. Existing version 1 notebooks keep their active turns and history. Optional metadata preserves chat identities across switches and relaunches.
- The left sidebar groups conversations by notebook. A collapsed list shows five chats plus pinned chats and the current one. Search runs on local snapshots, prioritizes titles and can open a specific turn, reader or saved item.
- The composer holds the model picker and a shortcut to the shared source selection. Short menus attach to the control that opened them and fit within the window. The keyboard shortcuts for search, naming a notebook and adding sources work from anywhere.
- Sources and Studio share the right edge. Sources handles import and selection. Studio separates Create from Saved. Detail views replace their parent in place. Expand the panel for a longer reading session. At narrow widths, Whichbit temporarily makes room by hiding the sidebar.
- Library and Settings use the whole window. Returning from Settings restores the previous page. Escape steps out one level at a time.
- Status belongs with the work. The sidebar shows model download progress while the notebook is active. A failed request leaves the composer available. Save failures keep retry and export actions visible.
- System file panels, standard text editing, window controls and the Mac menu bar retain native behavior. The in-window controls use the same typography, hover feedback, borders and keyboard hints in both appearances. Panel and menu transitions respect Reduce Motion.

## Visual identity and layout

The icon uses three turning pages drawn in the app’s ink and paper palette. A wider tonal range in light mode separates navigation, writing and reading. Neutral gray indicates hover. A stronger fill and heavier text indicate selection. Red and green are reserved for status and destructive actions.

The composer stays at the bottom as a new conversation begins. The header names the notebook. The composer shows how many sources are selected. The writing surface expands with the draft. Suggestions are available when the field is empty. Menus open above the writing area to keep the draft visible. A short task such as pasting a link stays near the control that opened it. Long-form tasks such as outlining a report get a reading column.

The sidebar ranges from 242 to 318 points. The composer is capped at 810 points. The Sources and Studio lists open at 300 to 352 points. At 1,270 points wide, the source reader defaults to 394 points, passage inspection to 381 and generation to 349. The center column keeps room for the composer. An inspector can be resized for the current item. Narrow windows temporarily hide navigation. Expanded reading has a bounded text width.

Citation numbers belong to individual turns. A selected number opens its exact saved excerpt. Other references are compact navigation rows, and restoring the saved item preserves the current study position.

## Model setup

First launch and Settings share a [task-based recommendation](MODELS.md). Whichbit stores the task locally. Existing notebooks bypass onboarding on upgrade. A skipped setup can be revisited in Settings. Downloading from onboarding selects the new model on success unless the user has switched models in the meantime.

The [pull endpoint](https://docs.ollama.com/api/pull) reports file progress. The UI names the current file stage and waits for a successful response and a local model listing before reporting readiness. The [delete endpoint](https://docs.ollama.com/api/delete) affects the shared runtime. Whichbit requires confirmation in the model row before removal.

## Library discovery

The starter screen stays offline and recommends one model from five curated tags. Task preferences rank fitting versions, with active aliases winning ties. Known digest aliases count as installed. Existing files require no download space. Memory estimates use the actual installed size when available. These preferences are editorial judgments, not performance measurements. Changing a task previews a choice without triggering downloads or switching models. Opening the browser loads the [official model directory](https://ollama.com/library), distinct from the [installed models endpoint](https://docs.ollama.com/api/tags). A family’s [versions page](https://ollama.com/library/gemma3/tags) is fetched only when opened. These public HTML pages may change. Parse failures keep the previous successful listing available when possible. The app does not execute page scripts or send search queries, device details or notebook content to the catalog. The scope is the official library. For community models, use Add by name.

Search uses local keywords and descriptions. The first size estimate uses 0.7 bytes per parameter plus 300 MB for common quantized weights. The detail view uses the largest advertised download size for a tag. For memory headroom, allow 15 percent overhead plus roughly 1 GB per 4K context tokens and reserve at least 3 GB or a quarter of physical memory for other processes. These are product heuristics. They do not measure tokens per second or check runtime support. Selection gives preference to a standard version with room to spare. Full tag search retains alternate quantizations and aliases.

## Interaction details

The folder and disclosure arrow use the same 28-point target. Notebook and chat names share a leading edge. The trailing slot holds either a pin or a contextual action so moving the pointer leaves the text in place. Keep both ends of long names visible for dates and version numbers. Opening another chat’s menu leaves the current conversation, draft and inspector intact.

Copy confirmation stays on the control that initiated it. Segmented controls move the selection background while their labels stay still. Both use native SwiftUI and respect Reduce Motion. The references were Bencho’s [copy field](https://bencho.dev/blocks/copy-field) and [tab bar](https://bencho.dev/blocks/tab-bar).
