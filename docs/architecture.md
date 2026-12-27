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

### Store and catalog

[NotebookStore](../Sources/Whichbit/Notebook/NotebookStore.swift) keeps the latest pending revision per notebook. Writes run on one serial queue and replace each file atomically. Selection changes wait 200 ms for further edits. Pending snapshots remain readable after a failure. Export, Trash and termination drain the writer. The app offers recovery when a save fails.

Startup opens the preferred notebook or the newest readable file. Background work checks each inactive summary against its file number, size and modification time. A missing or invalid summary is rebuilt from the notebook. The hidden `.catalog-v1` directory is disposable. Summary values cannot be written back as notebooks. Search shows titles first, then loads one notebook at a time for localized substring matching. An active draft takes precedence over saved text.

## From question to citation

1. Import files or snapshot a public URL. PDFKit extracts PDF text and Vision handles scans.
2. Retrieval ranks overlapping passages from the selected sources. It uses term frequency and optional local English sentence embeddings. The context budget limits the excerpts sent to the model.
3. Whichbit sends the question, excerpts and optional recent turns to the [local Ollama chat endpoint](https://docs.ollama.com/api/chat). Studio requests [structured output](https://docs.ollama.com/capabilities/structured-outputs) for its tools.
4. Each answer or generated item keeps its own evidence. Citation numbers index those excerpts, so deleting a source does not erase previously cited text. A valid number alone cannot establish that the text supports a claim.

### Request lifetime

[PassageIndex](../Sources/Whichbit/Notebook/Retrieval.swift) caches split text and term counts within an estimated 64 MiB budget. Entries are keyed by notebook, source, immutable page revision and tokenizer version. Renames and selection changes reuse text features. Only selected passages contribute to scoring statistics. Large selections can fall back to uncached ranking. Memory pressure clears the index.

[ContextPlan](../Sources/Whichbit/Workspace/ContextPlan.swift) reserves space for output, instructions and recent turns. It estimates passage costs, then numbers the final excerpts. The estimate is approximate across models. The workspace records observed prompt counts when supplied and elapsed time to the first visible stream update in memory.

[GenerationRequest](../Sources/Whichbit/Workspace/GenerationRequest.swift) snapshots the model, settings and selected sources. Completion checks the request and original destination before writing. A chat response can land in an archived conversation while another draft stays open. A separate [recovery journal](../Sources/Whichbit/Workspace/Recovery.swift) retains the pending prompt and partial chat text independently of the next draft. Its local sidecar is excluded from portable backups. Studio output retains its own cited excerpts.

Imports use at most two file workers, one on Macs with 8 GiB of memory or less. Vision runs one recognition request at a time. The [import session](../Sources/Whichbit/Workspace/Imports.swift) makes complete sources usable as workers finish and inserts them in input order. The session retains the original notebook ID across navigation. Exact PDF and image repeats can reuse an existing source by content digest within the running app. The notebook stays authoritative for normalized duplicate detection. Web imports enforce a byte limit on the streamed response.

## Local models

Whichbit tries the local Ollama service on port 11434 before starting the bundled runtime on port 11485. Guided model selection works offline. Opening the directory fetches public metadata and caches successful results for six hours. Search filters that data locally. Model downloads require an explicit action and report progress for the current file.

See [model selection](models.md) for the sizing assumptions and [testing](testing.md) for verification.
