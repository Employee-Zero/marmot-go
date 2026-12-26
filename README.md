<p align="center"><img src="docs/assets/readme/marmot.png" width="128" alt="Marmot Go"></p>

# Marmot Go — AI-Powered Alternative to Mac Finder & Spotlight

[Project home](https://github.com/Employee-Zero/marmot-go) · [Releases](https://github.com/Employee-Zero/marmot-go/releases)

Search your files by meaning, browse folders, launch apps and open websites from a global shortcut. File indexing and inference run on your Mac.

## Using Marmot Go

- Use Smart Search in a folder or across the index. Change the scope without retyping your query.
- Set a global shortcut under **Settings → Quick Search**. The floating search panel keeps the file browser in place. Add website aliases and web search templates there.
- Browse files in gallery or list view. Use **View** to customize navigation buttons, sidebar items and text size.
- Add folders in the sidebar’s Index section. Clipboard history and screenshot capture are optional.
- Choose English, Simplified Chinese or System Default in **Settings → General**. New installations start in English.

## Installation and updates

Marmot Go 1.0.0 targets Apple silicon and macOS 26 or later. Find public builds on the [Releases page](https://github.com/Employee-Zero/marmot-go/releases). When available, open the versioned DMG and drag **Marmot Go.app** into Applications. Quit the previous version before replacing it.

Marmot Go checks its own GitHub releases at launch, at most once a day after a successful check. Use **Marmot Go → Check for Updates…** to check manually. The app offers a link to download a newer stable version. Its preferences and data are independent, with the index under `~/Library/Application Support/Marmot Go` by default.

## Models and licenses

The installer excludes the Jina model checkpoints. First-time semantic search needs a separate embedding model. Model downloads use the original Omni release assets for [embeddings v5.1](https://github.com/hanxiao/omni-macos/releases/tag/embed-weights-v5.1), [OCR v1](https://github.com/hanxiao/omni-macos/releases/tag/ocr-weights-v1) and [Decision v1](https://github.com/hanxiao/omni-macos/releases/tag/decision-weights-v1). The embedding fallback uses pinned Jina AI revisions on Hugging Face. Downloads are checked against SHA-256 hashes. Installed models remain in Application Support across updates. Decision requires at least 32 GB of unified memory. Availability depends on the upstream services.

Jina AI licenses its [Nano](https://huggingface.co/jinaai/jina-embeddings-v5.1-omni-nano-retrieval-mlx), [Small](https://huggingface.co/jinaai/jina-embeddings-v5.1-omni-small-retrieval-mlx), [OCR](https://huggingface.co/jinaai/jina-ocr-v1) and [Decision](https://huggingface.co/jinaai/jina-decision-v1) weights under [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/). Obtain separate permission for commercial use. Redistribution requires attribution, a license link and identification of modifications.

The software is licensed under [Apache 2.0](LICENSE). See [NOTICE](NOTICE) and [third-party licenses](THIRD-PARTY-NOTICES.txt).

## Acknowledgments

Based on [Omni 0.24.3 by Han Xiao](https://github.com/hanxiao/omni-macos/tree/v0.24.3). Thank you to Han Xiao and the upstream contributors for the local search engine and macOS application. See the [original citation](CITATION.cff). Marmot Go independently maintains the file browser, quick launcher, navigation, localization and release channel.
