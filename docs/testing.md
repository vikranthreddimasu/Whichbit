# Testing Whichbit

Run `scripts/swift test` on macOS. The tests cover migration, draft isolation, chat order, pinning, search, source selection, citation navigation, settings, model selection, document handling and exports. Integration tests are opt-in.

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
