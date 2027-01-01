# Onote design

How the Mac app looks, and why. The values live in
`Packages/LectureKit/Sources/LectureKit/DesignTokens.swift`. When this page and
that file disagree, the file is right.

Code comments cite the section numbers below, so keep them.

## 1. Theme

A dark wood with one warm light in it. Each course gets its own clearing: a
photograph-like scene that appears beside its name in the sidebar, across the top
of its folder in the library, and behind the title while you record it.

The app is dark only. People read lectures back at night, and the scenes need a
dark ground. There is no light theme.

A course, a note and a form each sit in a folder: one fill, one hairline, rounded
corners. Scenes run to the edge of a folder's header and never pass under body text.

## 2. Palette

| Token | Hex | Job |
|---|---|---|
| `board` | `#0A0F0B` | The window |
| `sheet` | `#141B16` | Sidebar, folders, reading pane |
| `wash` | `#1E2720` | Selection, buttons, fields, code |
| `ink` | `#ECE8E0` | Headings and prose |
| `inkSoft` | `#868D84` | Secondary text |
| `rule` | `#2C362E` | Hairlines |
| `plate` | `#876A37` | Button borders, focus, the selected row's edge |
| `stamp` | `#E8A84A` | The warm light |

Contrast, measured from the hex values:

| | `board` | `sheet` | `wash` |
|---|---|---|---|
| `ink` | 15.82 | 14.34 | 12.58 |
| `inkSoft` | 5.67 | 5.14 | 4.51 |
| `stamp` | 9.33 | 8.46 | 7.42 |
| `plate` | 3.82 | 3.46 | 3.04 |
| `rule` | 1.54 | 1.40 | 1.23 |

`rule` is never text and never the only edge of a control. `plate` is never text.

`stamp` means one of four things: this is recording, this is the action to take,
the lecturer said this is on the exam, or this removes something. Courses are told
apart by their scene and their name, never by a colour.

## 3. Typography

| Token | Face | Size | Use |
|---|---|---|---|
| `micro` | Mono | 11 | Times, file paths |
| `caption` | Display | 13 | Dates, durations, section labels |
| `ui`, `uiBold` | Charter | 15 | Controls and rows |
| `code` | Mono | 15 | Code in a note |
| `bodyText`, `runIn` | Charter | 17 | Notes and transcripts |
| `h3` | Charter Bold | 22 | Heads inside a note |
| `h2` | Display | 28 | Section titles |
| `h1` | Display | 35 | Lecture title |
| `plateTitle` | Display | 44 | Course title |

The display face is Bluu Next and the mono is Commit Mono when they are installed.
Neither ships with the app. Without them it uses Hoefler Text and Menlo, which
every Mac has. Charter also comes with macOS.

Body text gets 8pt of extra leading, because light type on a dark ground needs the
room.

## 4. Spacing

The base unit is 4pt: 4, 8, 12, 16, 24, 32, 48, 64. Hairlines are 1pt.

Prose holds a 512pt column, about 68 characters, at every window size. Code, tables
and display maths may be wider, up to 840pt, and scroll inside their own block.

Folders have a 12pt corner radius. Buttons inside them use 6pt.

## 5. Components

### 5.1 Sidebar row

Scene thumbnail, then the course code. The selected row fills with `wash` and gets
a `plate` line on its left edge. A `stamp` dot marks the course being recorded.

### 5.2 Course folder

The scene runs across the header with the course code in `plateTitle` over its dark
side. Lectures are rows inside the same folder. `Unsorted` is always last.

### 5.3 Record screen

Scene, state, title, clock and the one button. Below it are the live transcript and
then the notes so far. No waveform and no bouncing bars: the level meter is a
pointer on a ruled scale.

### 5.4 Lecture row

Title, then date and length. The six lines on the left are drawn closer together
when the lecturer spoke faster. An unfinished lecture says so in words.

### 5.5 Note reader

One folder holding the note, with the transcript underneath. A callout that quotes the lecturer about an exam gets a
`stamp` edge. Code sits on `wash` and scrolls sideways.

### 5.6 Menu bar panel

240pt wide on a solid `board` ground. It shows one full-width button, always in the
same place and bound to Return, except while a recording is starting or being
written up. The ground is solid because a tint over the
system material turns grey on a Mac in light mode and takes the text with it. The
menu bar icon is a template image, so macOS colours it.

## 6. Motion

| Token | Length | Use |
|---|---|---|
| `tap` | 90 ms | Button press |
| `settle` | 140 ms | Hover, selection |
| `mount` | 220 ms | A view arriving |
| `press` | 380 ms | A course or note opening |
| `pulse` | 2 s | The recording disc, nothing else |

Motion uses opacity, transform and masks only, with no springs. Under Reduce Motion, `tap` and `settle`
are instant, and `mount` and `press` become a 100 ms crossfade.

## 7. Legibility

These rules win over everything above.

1. Text measures at least 4.5:1 on every plane it may sit on.
2. Edges of controls measure at least 3:1.
3. Nothing is drawn under body text.
4. Colour never carries a state alone. Recording also changes a shape and a word.
5. `DesignTokensTests` measures the shipped colours on every test run, so a token
   that breaks rule 1 or 2 fails the build.
