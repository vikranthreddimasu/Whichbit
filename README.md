# Whichbit

**A local research notebook for Mac**

Ask questions about your files in separate chats, follow citations to the original passages and create study materials in Studio. Whichbit runs locally with Ollama.

[Download for Mac](https://github.com/vikranthreddimasu/Whichbit/releases/download/v1.10.3/Whichbit-1.10.3-arm64.dmg) · [Website](https://whichbit.vikranth.me/) · [Release notes](https://github.com/vikranthreddimasu/Whichbit/releases/tag/v1.10.3) · [Changelog](CHANGELOG.md)

![Whichbit showing the passage behind an answer in the fictional Redwood Forests notebook](website/public/preview.png)

[Chats](website/public/chats.webp) · [Sources](website/public/light-sources.webp) · [Studio](website/public/studio.webp) · [Briefing](website/public/light-briefing.webp) · [Flashcards](website/public/Flashcards.webp) · [Models](website/public/setup.webp)

## Install

Requires **Apple silicon and macOS 15 or later**. Download the DMG, drag Whichbit into Applications, eject the image and open the app. Ollama is included. Allow additional storage for your model.

This public build is ad hoc signed and has **not been notarized by Apple**. If macOS says it cannot verify that Whichbit is free of malware, follow [Apple’s first-open instructions](https://support.apple.com/en-us/102445).

1. Open Whichbit from Applications. Click **Done** in the warning to keep the app.
2. Only if you trust this copy, open **System Settings → Privacy & Security**. Scroll to Security, find Whichbit, click **Open Anyway** and confirm.
3. If the button is missing, try launching Whichbit again. The option appears for about an hour after a blocked launch. Stop if macOS reports malware or damage.

To check the download, save the [checksum](https://github.com/vikranthreddimasu/Whichbit/releases/download/v1.10.3/Whichbit-1.10.3-arm64.dmg.sha256) beside the DMG and run the following in that folder.

```sh
shasum -a 256 -c Whichbit-1.10.3-arm64.dmg.sha256
```

You can also [build from source](#build-and-test).

To update, quit any previous version and replace the app in Applications. The original notebook folder, preferences and `.folio` backups remain compatible.

## Start a notebook

1. **Choose a task.** Review one suggestion based on your Mac’s memory, available storage and context size. Download a model, select an installed one or set up later. Whichbit suggests Gemma 4 12B for everyday research and GPT-OSS 20B for comparisons when they fit. [See model choices](docs/models.md).
2. **Add sources.** Try the fictional Redwood Forests notebook or press **⌘N**. Drop in files, paste text or import a public HTTPS page. Open Sources with **⌘3** to search, read and select material for every chat in the notebook.
3. **Ask a question.** Press Return to send. Click a citation to read the passage. Use **Create note…** to edit, preview and save an answer. Start a separate conversation with **⌘T**.
4. **Create something.** Open Studio with **⌘2**. Choose a tool, a focus and a length. Use the source picker to override the notebook selection for this creation. Find results under Saved. Export Markdown, PDF or structured CSV where available, or reuse an output as a source. Audio overviews use macOS voices and export as scripts.

## Your data

Notebooks are stored as unencrypted files on your Mac. Press **⇧⌘E** to back up a notebook and **⇧⌘O** to restore a separate copy. Web imports, model browsing and downloads use the network. Once you have a model, you can work offline.

[Shortcuts, privacy and file limits](docs/guide.md) · [Architecture](docs/architecture.md) · [Testing](docs/testing.md) · [Releases](docs/releasing.md)

## Build and test

With Xcode 26 or newer, the Swift 6.2 toolchain and standard macOS command line tools, run the following from this folder.

```sh
scripts/swift test
scripts/package
open dist/release/Whichbit.app
```

The package includes Ollama. Running the bare executable with SwiftPM requires a separate local Ollama service.

## Contributing

Issues and pull requests are welcome. Include your macOS version, model tag and a minimal example using fictional data. Never attach your own notebook or source documents to a public report. Run `scripts/swift test` before sending changes.

Whichbit is released under the [MIT license](LICENSE). The packaged app includes [Ollama](https://github.com/ollama/ollama) and its third-party notices in Contents/Resources/Ollama. No model weights are distributed. Check the license for each model you download.

## Project history

Whichbit began as [Offline Notebook LM](https://github.com/vikranthreddimasu/Whichbit/tree/legacy). The native Mac app was developed separately before the two Git histories were joined here. The `legacy` branch preserves the earlier desktop app. [Original Whichbit releases and pull requests](https://github.com/vikranthreddimasu/Whichbit-archive) retain their original dates and discussion.
