# Whichbit

**A local research notebook for Mac.**

Ask questions about your documents, follow citations back to the original passages, and turn what you learn into notes, study guides, or presentations. Whichbit runs its models on your Mac with Ollama.

[Download for Mac](https://github.com/vikranthreddimasu/Whichbit/releases/download/v1.7.0/Whichbit-1.7.0-arm64.dmg) · [Website](https://whichbit.vikranth.me/) · [Release notes](https://github.com/vikranthreddimasu/Whichbit/releases/latest)

![Whichbit showing the passage behind an answer in the fictional Redwood Forests notebook](website/public/preview.png)

## Install

Requires **Apple silicon and macOS 15 or later**. Download the DMG, drag Whichbit into Applications, eject the image and open the app. Ollama is included. Allow additional storage for your model.

This public build is ad hoc signed and has **not been notarized by Apple**. macOS may block it. Review [Apple’s guidance](https://support.apple.com/en-us/102445) and proceed only if you trust the download. You can verify the downloaded file against the SHA-256 checksum on the release page or [build from source](#build-and-test).

To update, quit any previous version and replace the app in Applications. The original notebook folder, preferences and `.folio` backups remain compatible.

## First run

1. Open Whichbit and select your main task. Review the recommended model and download size, then choose **Download**, **Use model** or **Set up later**. You can try the included **Redwood Forests** notebook, an original fictional field study, or press **⌘N** to create one.
2. Whichbit checks for Ollama at 127.0.0.1 on port 11434. If unavailable, it starts the included Ollama runtime on port 11485 with cloud features disabled. It uses the usual local model folder at `~/.ollama/models`. If you already have a local chat model, pick it in the composer.
3. To revisit setup, click **Set up model** in the composer or open **Settings → Local models** with **⌘,**. Choose **Download** next to the recommended model. Keep Whichbit open while the files arrive. Whichbit selects your first model automatically. If the runtime cannot start, launch [Ollama for Mac](https://ollama.com/download/mac) and click **Refresh**.
4. Press **⌘I** or drop files into the window. You can also paste text or use a public HTTPS article, text file or PDF. Review the extracted text by opening a source. Use the checkmarks or the source menu in the composer to control retrieval. Secondary-click a source to isolate it.
5. Ask a question and press Return, or open **Suggestions** in an empty composer to run a suggested question. Open a numbered reference or **Passages** to see exactly what was sent. Use **Save to notes** to edit an answer. Choose **New chat** to keep a conversation in the sidebar and start again.
6. Click the upper-right panel icon or press **⌘2** to open **Studio** for an audio overview, mind map, briefing, flashcards, quiz, slide deck, study guide, table, FAQ, timeline or custom report. Choose a focus and item count. Find the result under **Saved**. Open its menu to export PDF, Markdown or structured CSV, or reuse it as source material. Audio overviews play locally with macOS voices. Exports include the script, not a recording.

## Make Whichbit yours

Use **⌘F** in Settings to filter sections by keyword. Press Return to open the first match.

- **Local models** suggests one model for your task. Start with Everyday, or choose Quick answers, Summaries, Compare sources or Writing. Whichbit remembers your task. It suggests Gemma 4 12B for general work, GPT-OSS 20B for comparisons, and smaller models for quick answers or limited memory. See [how models are chosen](MODELS.md). Selecting a task never changes your active model. Disk space refers to your home volume. Ollama can use a different location. You can keep working while a download runs. Click the download in the sidebar to check progress for the current file, cancel, or retry.
- **Browse Ollama library** opens the [official library](https://ollama.com/library) inside Settings. Click **Help me choose** to return to a single recommendation. To explore on your own, start with a task like writing or coding, search for a family or tag, or choose **Good fit**. Select a family to see suggested sizes. **All versions** reveals the full tag list, including technical variants. Click **Download** to use the built-in Ollama service.
- **Good fit** estimates available memory for the smallest advertised size. On a model’s detail screen Whichbit checks each listed file size, using the upper end for size ranges. Actual speed and memory use vary with the model, context window, hardware and other running apps. Check model licenses before using them. Cloud-only and known non-chat entries are listed for context and unavailable for chat downloads.
- **Add by name** accepts a local chat model tag such as `gemma4:12b` or a pasted `ollama pull` command. Whichbit extracts the name without running shell commands. Additional downloads keep your current selection. Click a model to switch, or use **Manage model** or **…** to update or remove it. Removal affects other apps that share this Ollama library. It keeps notebooks and saved work intact.
- **General** previews light, dark, and system appearance and shows a live sample of the reading size.
- **Chat** lets you choose answer length and format, show or hide suggestions, and decide whether to include up to two prior exchanges in follow-ups. Local models vary in how closely they follow style requests. Studio keeps its own formats. Context size applies to both chat and Studio. Start with 8K tokens, lower it if memory is tight, and stay within your model’s limit.
- Preferences save immediately. Use the reset controls in General or Chat to restore defaults for that section.

## Library and privacy

**⌘O** opens the library. **⌘K** searches the current notebook. **⌘1** and **⌘2** toggle the sidebar and Studio. **⇧⌘N** creates a note. **⌘.** stops a running request. Use **Esc** to close the current menu or return to the previous view. In a menu, use **↑** and **↓** to highlight an option and **Return** to choose it. Open **Settings → General** to change appearance or reading size. **Settings → Keyboard shortcuts** lists the other commands.

Open a source or saved result to read it alongside the conversation. Use the expand button in the panel header for more space. Drag the divider to adjust the reading width or double-click it to restore the default for that view. Select a numbered reference to see that passage, then use the arrows or choose another passage. When reading evidence from a saved item, use the back button to return to that item. Draft questions and imports stay with each notebook while the app runs. Finish importing or save notes before quitting.

Use the arrows above **Whichbit** or press **⌘[** and **⌘]** to move between recently opened sources and saved items. Whichbit remembers your source search and selected passage from a saved item. Switching notebooks clears this reading history.

Click **Whichbit** in the sidebar or the notebook name above your draft to switch notebooks. The adjacent **…** menu offers rename, export and deletion.

The app saves individual, unencrypted JSON notebooks under `~/Library/Application Support/Folio/Notebooks`. **⇧⌘E** saves a portable .folio backup. **⇧⌘O** restores a backup as a separate copy. The notebook menu can also export Markdown. Saved passages survive removal of an original source. Review backups, answers and exports before sharing them. Move a notebook to the Trash from its menu to remove it from the library.

Chat requests go to loopback. The app filters cloud tags and remote model metadata. Use a trusted local Ollama server and model. Opening the browser fetches the public directory from ollama.com. Selecting a family can fetch its version list. Search text is filtered locally. Whichbit caches successful listings for six hours and can reuse older copies when offline. Downloading models contacts the model registry. Web imports contact the URL and may follow redirects. Imported source text, history and generated materials are stored on this Mac. No account, API key or hosted database is needed.

## Limits and troubleshooting

- Supported inputs include PDF, DOCX, RTF, text, Markdown, HTML, CSV, TSV, JSON, VTT, SRT and common image formats. Files are limited to 64 MB and extracted text to 4 MB per source. Import a transcript for audio or video. Scanned pages use Vision. OCR and document extraction can lose formatting, tables or handwriting. Web import reads static public content. Snapshots do not automatically sync.
- Retrieval ranks overlapping passages using term frequencies and optional on-device English sentence embeddings. Up to 18 excerpts fit in a request, often fewer. The model sees a short window of recent conversation. For exhaustive coverage, work in sections or restrict selection. On very large libraries, startup and search may slow down because notebooks load into memory.
- Small local models can be slow or make mistakes. Whichbit checks citation numbers, not whether each claim follows from a passage. Quizzes can still contain ambiguous choices. Invalid items are filtered. If generation fails, try fewer sections, a clearer focus or a stronger model. Model and context support vary with Ollama versions.
- This is an individual offline workspace. It does not replicate cloud sharing, Google account sync, automatic web research, YouTube ingestion or generated video. Mind maps are expandable topic branches. Audio uses installed English voices.

## Build and test

With Xcode 26 or newer, the Swift 6.2 toolchain, Python 3 and standard macOS command line tools, run the following from this folder.

```sh
scripts/swift test
scripts/package
open dist/release/Whichbit.app
```

The packaging script fetches the pinned Ollama 0.40.26 Darwin distribution from its official release, checks SHA-256 and includes the runtime licenses. It signs and strictly verifies a temporary staged copy before copying to the workspace. Synced folders may attach Finder metadata that fails strict verification. Use the installed copy outside the synced folder. For development, open Package.swift in Xcode or run `scripts/swift build`. The bare executable needs an existing local Ollama service.

For the opt-in integration test, start a separate Ollama server with `OLLAMA_HOST=127.0.0.1:11486 OLLAMA_NO_CLOUD=1 .local/ollama/ollama serve` and ensure it has gemma4:12b. Run `WHICHBIT_LIVE=1 scripts/swift test`. Set `WHICHBIT_TEST_MODEL=gpt-oss:20b` to test that model instead. The test uses only the included fictional source texts.

See [the design notes](DESIGN.md) for the product research and scope, and [testing](TESTING.md) for instructions on generating a visual review.

## Distribution and contributions

On Apple silicon, install uv and use `scripts/distribute` to package a local release with dmgbuild, verify the mounted app and generate the checksum in dist. By default the script uses a local signature and does not submit to Apple. See [Developer ID distribution](scripts/RELEASE.md) for notarization. The [website](website/README.md) is deployed separately.

Issues and pull requests are welcome. Include your macOS version, model tag and a minimal example using fictional data. Never attach your own notebook or source documents to a public report. Run `scripts/swift test` before sending changes.

Whichbit is released under the [MIT license](LICENSE). The packaged app includes [Ollama](https://github.com/ollama/ollama) and its third-party notices in Contents/Resources/Ollama. No model weights are distributed. Check the license for each model you download.
