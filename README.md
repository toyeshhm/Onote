<p align="center"><img src="site/assets/social.jpg" alt="Six course folders standing side by side, one open, under the words Every lecture, filed where it belongs." width="100%"></p>

# Onote

[![check](https://github.com/toyeshhm/Onote/actions/workflows/check.yml/badge.svg)](https://github.com/toyeshhm/Onote/actions/workflows/check.yml)

Onote is a Mac app that records a lecture, transcribes it on your Mac, writes study notes, and files them in your Obsidian vault under the right course.

**[See it at lecture-notes-mac.vercel.app](https://lecture-notes-mac.vercel.app)**

![Onote recording a lecture, with the live transcript under the timer](Snapshots/record-live-dark.png)

## What it does

**Listens without uploading.** The transcript comes from Parakeet, running on your Mac's Neural Engine. The app never uploads the audio. If you turn on keeping it, it goes in your vault, and syncs if your vault does. The text of the transcript goes to Claude, because that is what the notes are written from.

**Writes as the lecture goes.** Every few minutes Claude updates the notes, so a battery that dies at minute fifty still leaves you something. A last pass covers the whole transcript.

**Works out the course.** It matches what the lecturer says against the course folders you already have. If it isn't sure, the note goes to `_Unsorted` with a warning at the top.

**Marks what's on the exam.** When a lecturer says something will be tested, the note quotes the line and sets it apart. Notes also carry a summary, key terms, open questions, Mermaid diagrams where a picture helps, and a short reading list.

**Takes PDFs and web pages too.** The text is read on your Mac, scans included, and the notes are filed the same way.

![A finished note in the reader](Snapshots/reader-dark.png)

## What you need

- An Apple silicon Mac on macOS 14 or later
- The [`claude` command line tool](https://docs.claude.com/en/docs/claude-code/setup), signed in. Notes use your normal Claude limits. Without it you get a recording and a transcript, and no notes
- An Obsidian vault, or any folder. The notes are plain Markdown
- About 500 MB for the speech model, downloaded once on first launch

The app checks all of this the first time it opens and tells you how to fix what's missing.

## Install

### Build it

```bash
git clone https://github.com/toyeshhm/Onote.git
cd Onote
brew install xcodegen
make install
open -a Onote
```

`make install` builds the app, puts it in `/Applications` and checks the copy that landed there. It quits a running Onote to replace it, so don't run it during a lecture.

### Or download it

Get the zip from the [latest release](https://github.com/toyeshhm/Onote/releases/latest) and drag `Onote.app` into `/Applications`.

The app isn't notarized, because that needs a paid Apple developer account. macOS will refuse to open it the first time. Go to **System Settings › Privacy & Security** and click **Open Anyway** next to its name. If you'd rather not trust a download, build it yourself.

Each new build has a new signature, so macOS may ask for the microphone again after an update.

## Where the notes go

```
MyVault/
  Courses/
    CS 314H/
      Lectures/
        2026-09-02 — Binary Search Tree Deletion.md
    _Unsorted/
      Lectures/
        2026-09-04 — Course Administration.md      it wasn't sure
```

Onote reads the vault fresh each time and keeps no index of its own, so you can rename, move or delete notes in Obsidian. If it changes its mind about the course by the end of a lecture, it moves the note and leaves no copy behind.

![The library, with one scene for each course](Snapshots/library-folio-dark.png)

## Before you record

Many schools need you to ask before recording a lecture, and the law differs by place. Check first.

The notes come from a speech model and a language model. Both make mistakes. Check anything that matters against the full transcript under the notes.

## Working on it

```bash
make check       # warnings as errors, the app build, then the tests
make app         # debug build
make snapshots   # redraw the screenshots
make release     # the signed zip, in dist/
```

The recording, transcription, course matching and vault code is in `Packages/LectureKit`, apart from the interface. Set `ONOTE_LIVE_CLAUDE=1` to also run the tests that call the real `claude` tool, which use a little of your Claude limit. Edit `project.yml`, not the Xcode project, which is generated. The look is written down in [DESIGN.md](DESIGN.md).

## Licence

[MIT](LICENSE). The scenery pictures were generated and aren't covered by it. See [NOTICE](NOTICE) for those and for the libraries Onote uses.

Made by [Toyeshh Medikonda](https://github.com/toyeshhm).
