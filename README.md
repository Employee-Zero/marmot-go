<p align="center"><img src="docs/assets/readme/marmot.png" width="128" alt="Marmot Go"></p>

# Marmot Go — AI-Powered Alternative to Mac Finder & Spotlight

[Project home](https://github.com/Employee-Zero/marmot-go) · [Releases](https://github.com/Employee-Zero/marmot-go/releases)

Search your files by meaning, browse folders, launch apps and open websites from a global shortcut. File indexing and inference run on your Mac.

![Marmot Go browsing Atlas Studio in gallery view](docs/assets/readme/browser.png)

## Find a file by what you remember

Add a folder to **Index** in the sidebar. Press **⌘F** and describe what you’re looking for. Try a subject from a document or a scene from a photo. Choose **Here** to narrow the search to the current folder or **All** to search across your index. The scope menu lists indexed locations and their file counts.

![Smart Search scope menu showing the current folder and all indexed locations](docs/assets/readme/search-scopes.png)

## Launch something without leaving your folder

Choose a global shortcut in **Settings → Quick**. Press it from another app, start typing an app name and press **Return** to open it. Continue typing to refine the results or use the arrow keys to select another match. Your main browsing window keeps its place. Search for settings such as **Wi-Fi**, **Sound Input**, or **Full Disk Access** to open the matching System Settings page.

![Quick Search finding Preview with its app icon and launch action](docs/assets/readme/quick-search.png)

Under **Settings → Quick → Websites**, click **Add Website…** to give a site a short alias. Enter an address for direct access, or a search URL containing `{query}` to send words to that site. The **Applications** tab lets you assign app aliases too.

<details><summary>Website shortcut settings</summary>

![New website settings for an alias, search URL, browser and optional keyboard shortcut](docs/assets/readme/website-editor.png)

</details>

## Browse and organize

- Browse in gallery or list view. In gallery view, press **⌘J** to adjust the space between icons. Drag from empty space to select files and folders. Grab any selected item to drag the group to Finder or another app that accepts files.
- Use **⌘↑** for the enclosing folder. Under **View → Toolbar Items**, choose which navigation and search controls to show. The View menu also controls sidebar items and text size.
- Open **Help → Keyboard Shortcuts** for the full reference. Clipboard history and screenshot capture are optional.
- Choose English, Simplified Chinese or System Default in **Settings → General**. New installations start in English.

<details><summary>Customize the toolbar</summary>

![View menu with independent Back, Enclosing Folder, Forward and Smart Search controls](docs/assets/readme/toolbar.png)

</details>

## Installation and updates

**Requirements:** Apple silicon and macOS 26 or later.

1. Download the DMG from the [latest stable release](https://github.com/Employee-Zero/marmot-go/releases/latest).
2. Open the disk image and drag **Marmot Go.app** into **Applications**. Quit any previous version first. This release is locally signed and has not been notarized by Apple. macOS may require **System Settings → Privacy & Security → Open Anyway** on first launch.
3. Open Marmot Go, choose a model, and add the folders you want to search. The model downloads separately from the app. The audio and video component downloads when first needed.

Marmot Go checks its own GitHub releases at launch, at most once a day after a successful check. Choose **Marmot Go → Check for Updates…** for a manual check. Models, preferences and the file index persist across app updates. The default index location is `~/Library/Application Support/Marmot Go`.

## Models and licenses

The installer excludes the Jina model checkpoints. First-time semantic search needs a separate embedding model. Model downloads use the original Omni release assets for [embeddings v5.1](https://github.com/hanxiao/omni-macos/releases/tag/embed-weights-v5.1-packed), [OCR v1](https://github.com/hanxiao/omni-macos/releases/tag/ocr-weights-v1) and [Decision v1](https://github.com/hanxiao/omni-macos/releases/tag/decision-weights-v1). The embedding fallback uses pinned Jina AI revisions on Hugging Face. Downloads are checked against SHA-256 hashes. Installed models remain in Application Support across updates. Decision requires at least 32 GB of unified memory. Availability depends on the upstream services.

Jina AI licenses its [Nano](https://huggingface.co/jinaai/jina-embeddings-v5.1-omni-nano-retrieval-mlx), [Small](https://huggingface.co/jinaai/jina-embeddings-v5.1-omni-small-retrieval-mlx), [OCR](https://huggingface.co/jinaai/jina-ocr-v1) and [Decision](https://huggingface.co/jinaai/jina-decision-v1) weights under [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/). Obtain separate permission for commercial use. Redistribution requires attribution, a license link and identification of modifications.

The software is licensed under [Apache 2.0](LICENSE). See [NOTICE](NOTICE) and [third-party licenses](THIRD-PARTY-NOTICES.txt).

## Acknowledgments

Based on [Omni 0.24.3 by Han Xiao](https://github.com/hanxiao/omni-macos/tree/v0.24.3). Thank you to Han Xiao and the upstream contributors for the local search engine and macOS application. See the [original citation](CITATION.cff). Marmot Go independently maintains the file browser, quick launcher, navigation, localization and release channel.
