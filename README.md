# Whichbit

**A local research notebook for Mac · 1.8.1**

Keep several conversations in one notebook. They share the same sources, while each keeps its own history and draft. Follow citations to the original text or turn your research into a briefing in Studio. Models run locally with Ollama.

[Download for Mac](https://github.com/vikranthreddimasu/Whichbit/releases/download/v1.8.1/Whichbit-1.8.1-arm64.dmg) · [Website](https://whichbit.vikranth.me/) · [Release notes](https://github.com/vikranthreddimasu/Whichbit/releases/tag/v1.8.1) · [Changelog](CHANGELOG.md)

![Whichbit showing the passage behind an answer in the fictional Redwood Forests notebook](website/public/preview.png)

[Chats](website/public/chats.webp) · [Sources](website/public/light-sources.webp) · [Studio](website/public/studio.webp) · [Briefing](website/public/light-briefing.webp) · [Flashcards](website/public/Flashcards.webp) · [Models](website/public/setup.webp)

## Install

Requires **Apple silicon and macOS 15 or later**. Download the DMG, drag Whichbit into Applications, eject the image and open the app. Ollama is included. Allow additional storage for your model.

This public build is ad hoc signed and has **not been notarized by Apple**. macOS may block it. Review [Apple’s guidance](https://support.apple.com/en-us/102445) and proceed only if you trust the download. To check the download, save the [checksum](https://github.com/vikranthreddimasu/Whichbit/releases/download/v1.8.1/Whichbit-1.8.1-arm64.dmg.sha256) beside the DMG and run the following in that folder.

```sh
shasum -a 256 -c Whichbit-1.8.1-arm64.dmg.sha256
```

You can also [build from source](#build-and-test).

To update, quit any previous version and replace the app in Applications. The original notebook folder, preferences and `.folio` backups remain compatible.

## Start a notebook

1. **Choose a task.** Review one suggestion based on your Mac’s memory, available storage and context size. Download a model, select an installed one or set up later. Whichbit suggests Gemma 4 12B for everyday research and GPT-OSS 20B for comparisons when they fit. [See model choices](MODELS.md).
2. **Add sources.** Try the fictional Redwood Forests notebook or press **⌘N**. Drop in files, paste text or import a public HTTPS page. Open Sources with **⌘3** to search, read and select material for every chat in the notebook.
3. **Ask a question.** Press Return to send. Click a citation to read the passage. Use **Save to notes** to edit an answer. Start a separate conversation with **⌘T**.
4. **Create something.** Open Studio with **⌘2**. Choose a tool, a focus and a length. Find results under Saved. Export Markdown, PDF or structured CSV where available, or reuse an output as a source. Audio overviews use macOS voices and export as scripts.

## Navigation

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

Finish importing and save open notes before quitting. The app saves individual, unencrypted JSON notebooks under `~/Library/Application Support/Folio/Notebooks`. **⇧⌘E** saves a portable .folio backup. **⇧⌘O** restores a backup as a separate copy. The notebook menu can also export Markdown. Saved passages survive removal of an original source. Review backups, answers and exports before sharing them. Move a notebook to the Trash from its menu to remove it from the library.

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
