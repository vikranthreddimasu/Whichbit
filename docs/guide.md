# Using Whichbit

## Navigation

You can keep reading or switch notebooks and chats while an answer or Studio item is being generated. It will be saved in the original notebook. A local model runs one request at a time. A separate file import can continue alongside it. Use the named Stop controls in the activity strip. ⌘. stops generation first, or import when generation is idle.

As answers arrive, scroll up to read earlier paragraphs and choose **Jump to latest** to follow again. After an interruption, use Retry, Copy or Discard in the original chat. Retry uses the same source IDs and model, with current chat history and settings. If a source is gone, review the selection and ask again.

## Sources and Studio

Open **Details** during import to stop individual files. Completed files are available immediately, even when a scan is still running. Questions use only sources ready and selected at send time. The list returns to file-picker order as results arrive. Exact repeat scans in the same session can reuse an existing source. Open the import report to find duplicates or retry unfinished files. During a scan, Details shows an excerpt from the first readable page. Check the final report for missing or limited text. A page with little text may be a title or a blank page. Only complete sources enter chat.

If Whichbit quits during a local import, reopen that notebook and choose **Retry import** or **Discard**. Retry checks the batch again, including files already saved. Missing files can be replaced or pasted. Web addresses stay in the link form for manual retry.

Search Sources for a title, file type or phrase. Text matches appear after titles. The notebook selection applies to every chat. In Studio, open the selected count to choose a different set for this creation. Apply commits the override. Escape or Cancel leaves the previous choice in place. Leaving the form restores the notebook default.

The latest answer always shows its tools. Hover over an earlier answer or tab to its tools to reveal them. Choose the bookmark icon (**Save to notes…**) to edit an answer, preview formatting and save a note with passages. In a quiz, **Review from beginning** keeps answers and **Reset quiz** clears them. Flashcards and quizzes reopen at the last item. Leaving an audio overview stops playback. Resume starts at the beginning of the last spoken line. Stop and rewind clears the position.

**Use as source** creates a snapshot of a Studio item. Follow **Derived from** to find the original. Exclude the snapshot when checking the underlying evidence independently. Coverage counts show how many selected sources supplied passages and how many were cited. Check the passages to assess whether they support a claim. Audio exports contain the script.

Click a folder to expand or collapse its conversations. Click the notebook title to open it. Use the chat’s **…** menu to rename, pin or delete it. Notebook sources and saved work remain available. Drag the reading panel divider to resize it or double-click to restore its default width.

| Action | Shortcut |
| --- | --- |
| Library · Search | ⌘O · ⌘K |
| Toggle sidebar · Studio · Sources | ⌘1 · ⌘2 · ⌘3 |
| Add sources · New note | ⌘I · ⇧⌘N |
| Previous or next chat | ⇧⌘[ · ⇧⌘] |
| Back or forward in a notebook | ⌘[ · ⌘] |
| Pin or unpin · Rename chat | ⌥⌘P · ⌥⌘R |
| Stop generation · Dismiss panel | ⌘. · Esc |
| Settings · All shortcuts | ⌘, · ⌘/ |

## Settings

- **Local models** lets you change tasks, browse the Ollama library or add a tag such as `gemma4:12b`. Choose a model from the composer to switch. Removing a model affects other apps that use the same Ollama library.
- **General** controls appearance and reading size. **Chat** controls length, format, suggestions and how much recent history to include. Context size applies to both chat and Studio.
- Whichbit checks for Ollama on port 11434, then starts the bundled runtime on port 11485 if needed. Models normally live in `~/.ollama/models`. If the runtime cannot start, open [Ollama for Mac](https://ollama.com/download/mac) and refresh Local models.

## Storage and privacy

Save notes before exporting. The local unencrypted `.recovery-v1.json` file holds interrupted requests, editor drafts, study progress, playback position and local file paths for interrupted imports. The paths are cleared after a completed batch or explicit dismissal. Deleting a saved item clears its study progress. Deleting a notebook clears its recovery entries. If this file is unreadable, Retry preserves a separate local copy before saving the current drafts. Typed changes are debounced for 300 ms. Streaming text is checkpointed about once a second. A crash can lose the most recent changes. Open the same chat, note, paste form or Studio tool to recover work. Discard an interrupted response to remove it from recovery. Chat drafts can also be saved in the notebook itself. The app saves individual, unencrypted JSON notebooks under `~/Library/Application Support/Folio/Notebooks`. The hidden `.catalog-v1` folder stores rebuildable title listings, including chat titles that may come from the first question or a draft. **⇧⌘E** saves a portable .folio backup of completed work. It excludes unsent chat drafts and the recovery file. **⇧⌘O** restores a backup as a separate copy. The notebook menu can also export Markdown. Saved passages survive removal of an original source. Review backups, answers and exports before sharing them. Move a notebook to the Trash from its menu to remove it from the library.

Chat requests go to the local Ollama server. The app filters cloud tags and remote model metadata. Use a trusted local Ollama server and model. Opening the browser fetches the public directory from ollama.com. Selecting a family can fetch its version list. Search text is filtered locally. Whichbit caches successful listings for six hours and can reuse older copies when offline. Downloading models contacts the model registry. Web imports contact the URL and may follow redirects. Imported source text, history and generated materials are stored on this Mac. No account, API key or hosted database is needed.

## Limits and troubleshooting

- Supported inputs include PDF, DOCX, RTF, text, Markdown, HTML, CSV, TSV, JSON, VTT, SRT and common image formats. Files are limited to 64 MB and extracted text to 4 MB per source. Import a transcript for audio or video. Scanned pages use Vision. OCR and document extraction can lose formatting, tables or handwriting. Web import reads static public content. Snapshots do not automatically sync.
- Retrieval ranks overlapping passages using term frequencies and optional on-device English sentence embeddings. Up to 18 excerpts fit in a request, often fewer. The model sees a short window of recent conversation. For exhaustive coverage, work in sections or restrict selection. The first question after opening a large notebook can take longer while the passage index is built. Search shows title matches first and then reads notebook contents in the background.
- Small local models can be slow or make mistakes. Whichbit checks that citation numbers refer to available passages. Read the passage to verify the claim. Quizzes can still contain ambiguous choices. Invalid items are filtered. If generation fails, try fewer sections, a clearer focus or a stronger model. Model and context support vary with Ollama versions.
- This is a single-user workspace. There is no cloud sharing or automatic sync. Audio uses installed English voices.
