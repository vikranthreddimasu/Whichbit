# How Whichbit works

Whichbit is one Swift Package executable. [WhichbitApp](../Sources/Whichbit/WhichbitApp.swift) creates the workspace, supplies the app’s preferences, registers Mac commands and flushes pending saves on exit.

| Directory | Responsibility |
| --- | --- |
| [Notebook](../Sources/Whichbit/Notebook) | Codable documents, storage, import, retrieval, search and PDF export |
| [LocalModels](../Sources/Whichbit/LocalModels) | Ollama lifecycle, model selection, downloads and registry metadata |
| [Workspace](../Sources/Whichbit/Workspace) | Active notebook, navigation, drafts, save ordering and generation |
| [Views](../Sources/Whichbit/Views) | SwiftUI screens, AppKit window integration and shared controls |
| [Tests](../Tests/WhichbitTests) | Temporary libraries, regression tests, integration checks and desktop captures |
| [packaging](../packaging) | App metadata, licenses, icon generation and disk image layout |
| [scripts](../scripts) | Build, distribution, gallery and website commands |

## Notebook compatibility

Each notebook is an unencrypted JSON file in `~/Library/Application Support/Folio/Notebooks`. Keep the original folder name, `.folio` extension, preference keys and bundle identifier stable across upgrades.

A notebook shares its sources, selection and saved outputs across chats. The current chat uses the original top-level turns. Older notebooks without an explicit chat ID use the notebook ID. Switching chats stores the outgoing history and draft before restoring the selected chat.

The workspace serializes writes and replaces each file atomically. An action on another notebook’s chat saves that notebook without navigating away from the current reader. Library loading skips unreadable files and reports them. Restoring a backup assigns a new notebook ID.

## From question to citation

1. Import files or snapshot a public URL. PDFKit extracts PDF text and Vision handles scans.
2. Retrieval ranks overlapping passages from the selected sources. It uses term frequency and optional local English sentence embeddings. The context budget limits the excerpts sent to the model.
3. Whichbit sends the question, excerpts and optional recent turns to the [local Ollama chat endpoint](https://docs.ollama.com/api/chat). Studio requests [structured output](https://docs.ollama.com/capabilities/structured-outputs) for its tools.
4. Each answer or generated item keeps its own evidence. Citation numbers index those excerpts, so deleting a source does not erase previously cited text. A valid number alone cannot establish that the text supports a claim.

## Local models

Whichbit tries the local Ollama service on port 11434 before starting the bundled runtime on port 11485. Guided model selection works offline. Opening the directory fetches public metadata and caches successful results for six hours. Search filters that data locally. Model downloads require an explicit action and report progress for the current file.

See [model selection](models.md) for the sizing assumptions and [testing](testing.md) for verification.
