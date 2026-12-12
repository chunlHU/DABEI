<p align="center">
  <img src="docs/images/logo.png" width="88" alt="Dabei Reader">
</p>

<h1 align="center">Dabei Reader（大备读书）</h1>

<p align="center">
  A local-first e-book reader for phones: your books stay on your phone. Nothing is uploaded, and the app never fetches books from the internet.
</p>

<p align="center">
  <a href="README.md">中文</a> ·
  <a href="https://dabeidushu.com">Download</a> ·
  <a href="PRIVACY.md">Privacy</a> ·
  <a href="docs/building.md">Build from source</a>
</p>

> **Beta v0.9.0**: the main features are done and being polished. Android works today; the iOS version is nearly feature-complete but not yet on the App Store, and you can build it from source for your own iPhone. Try it and [report issues](https://github.com/chunlHU/DABEI/issues).

| Shelf | Reading (night) | Notes | Note detail | Statistics (night) |
|---|---|---|---|---|
| <img src="docs/screenshots/shelf.png" width="160"> | <img src="docs/screenshots/reader-dark.png" width="160"> | <img src="docs/screenshots/notes.png" width="160"> | <img src="docs/screenshots/note-detail.png" width="160"> | <img src="docs/screenshots/stats-dark.png" width="160"> |

<sub>Book titles, authors and text in the screenshots are made-up test content. The interface is shown in Chinese; English is available in settings.</sub>

## Features

- **Huge files open instantly**: a TXT file of several hundred MB shows text in about 0.7 s on first open; the table of contents is built in the background (about 2 s for 200 MB and 50,000+ chapters).
- **Smart text handling**: detects GBK / GB18030 / Big5 / UTF-8; finds chapters ("第一章", "卷一", "Chapter 1" …) and splits books without headings into sections; rejoins lines that were hard-wrapped at a fixed width.
- **Careful CJK typesetting**: TXT and EPUB share one layout engine with a consistent line grid, punctuation compression, justification, first-line indent and CJK–Latin spacing. Font, size, weight, line and paragraph spacing and margins are all adjustable.
- **Formats**: TXT, EPUB, MOBI / AZW3 (converted to EPUB on import), PDF (original pages, paging, zoom, excerpts and doodles).
- **Clean-up**: hides ads, URLs and repeated promotional lines mixed into the text of some files; you can always reveal the original, mark "not an ad", or add your own rules.
- **Listen**: reads aloud with the phone's text-to-speech engine, after normalising numbers and symbols for Chinese speech; highlights the current sentence, turns pages, works with the lock screen and headphones, has a sleep timer.
- **Notes**: text or voice notes on selected text; underline, wavy line, highlight; categories and colours; links between notes; export as a Markdown folder that Obsidian opens directly, or as image cards (optionally with an illustration painted from your own photo by a vision model you set up yourself).
- **Classics**: public-domain books typeset by Dabei Reader, added to your shelf in one tap; the first is the *Analects* (论语).
- **Library**: tags, booklists, filters, "reading now", reading statistics and a log of paper books you've finished.
- **Interface**: light / dark / follow system; Simplified Chinese, Traditional Chinese, English. On tablets it switches to two columns (a sidebar you can collapse and customize), with the AI panel docked at the side.
- **Sync (optional)**: keep your shelf, progress and notes in step across phones through your own WebDAV (Nutstore, a NAS) or S3-compatible storage, never through our servers; book files can sync too, over Wi-Fi only.
- **Your data, your copy**: back up everything in one tap and restore it later. Notes inside a backup are plain Markdown files, readable without this app.

## Privacy

- No account, no ads, no analytics, push or other third-party data SDKs; device identifiers are never read.
- Book files and their text are never uploaded to us; book files go to your own storage only if you turn on book-file sync.
- Network access in this version: checking the official site for a new version when the app opens (can be turned off) and downloading a reading font when you choose to, neither of which sends anything about you; the optional AI Q&A and AI photo repaint, only to the provider you set up yourself; Wi-Fi transfer, a page served on your local network while that screen is open; and the optional sync, only to the storage you set up yourself.
- No online book sources, book stores or web scraping: it reads books you import yourself, plus public-domain books re-typeset by Dabei, which the in-app Library downloads from the official site (checked against their checksums).

See [PRIVACY.md](PRIVACY.md).

## Download

Beta APKs for Android are available at [dabeidushu.com](https://dabeidushu.com) and under [Releases](https://github.com/chunlHU/DABEI/releases), each with checksums.
Once installed, the app tells you when a new version is out (you can turn this off under Me → Version). Install the update over the old one; your data is kept. **Do not uninstall first.**

- Installs on Android 7.0 and later; exporting notes and saving backups need Android 10 or later.
- The iOS version is not on the App Store yet; follow [docs/building.md](docs/building.md) to build it for your own iPhone (a Mac is needed). Folder scanning and volume-key page turns are not available on iOS (the system does not allow them).

## Build from source

Requires Flutter 3.50 (stable).

```bash
flutter pub get
flutter test
flutter run
```

See [docs/building.md](docs/building.md) for the full guide (Android packaging and signing, iOS, code generators) and [docs/architecture.md](docs/architecture.md) for how the code is organised. Both are written in Chinese.

## Contributing

- Bugs and ideas: open an [issue](https://github.com/chunlHU/DABEI/issues). **Please never upload copyrighted book files**; describe the problem or attach a small sample you made yourself.
- Code: read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Security issues: please report privately, see [SECURITY.md](SECURITY.md).
- Community guidelines: [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md). Release notes: [CHANGELOG.md](CHANGELOG.md).

## License

The code is licensed under the [Apache License 2.0](LICENSE). Third-party components and their licenses are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

The name "大备读书 / Dabei Reader" and the app icon are not covered by the license: you are welcome to modify and publish the code, but please use a different name and icon. See [TRADEMARK.md](TRADEMARK.md).

Copyright 2026 chunlHU
