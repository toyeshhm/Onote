import Foundation
import Testing

@testable import LectureKit

@Suite("Callout repair")
struct FixCalloutsTests {

    @Test("an unprefixed body line is pulled into the callout")
    func prefixesBodyLines() {
        // Obsidian drops unprefixed lines out of the callout box.
        let fixed = fixCallouts("> [!abstract] In one line\nBinary search trees.\n\nAfter.")
        #expect(fixed == "> [!abstract] In one line\n> Binary search trees.\n\nAfter.")
    }

    @Test("already-correct callouts are left alone")
    func leavesCorrectCalloutsAlone() {
        let ok = "> [!note] T\n> body\n\nplain"
        #expect(fixCallouts(ok) == ok)
    }

    @Test("code fences are never rewritten")
    func doesNotTouchFences() {
        // A fence right after a callout is the case that catches a naive
        // implementation: the callout is still "open" when the fence starts.
        let fenced = "> [!tip] X\n> a\n\n```py\nnot > a callout\n```"
        #expect(fixCallouts(fenced) == fenced)

        let tilde = "> [!tip] X\n~~~\nnot > a callout\n~~~"
        #expect(fixCallouts(tilde) == tilde)
    }
}

@Suite("Mermaid repair")
struct FixMermaidTests {

    @Test("a well-formed diagram is left exactly as it is")
    func keepsGoodDiagrams() {
        let ok = "before\n```mermaid\nflowchart TD\n  A[start] --> B[end]\n```\nafter"
        #expect(fixMermaid(ok) == ok)

        // The type keyword can carry a direction or a suffix.
        let state = "```mermaid\nstateDiagram-v2\n  [*] --> Idle\n```"
        #expect(fixMermaid(state) == state)
    }

    @Test("a block with no diagram type is downgraded, not dropped")
    func downgradesUnknownType() {
        // Whatever this is, Mermaid renders it as a red error box. The content
        // is still worth reading, so it becomes text rather than disappearing.
        let bad = "```mermaid\nA --> B\nB --> C\n```"
        #expect(fixMermaid(bad) == "```text\nA --> B\nB --> C\n```")
    }

    @Test("an unclosed node label is downgraded")
    func downgradesUnbalancedBrackets() {
        let bad = "```mermaid\nflowchart TD\n  A[start --> B[end]\n```"
        #expect(fixMermaid(bad).hasPrefix("```text\n"))

        // Counted across the block, not per line: a subgraph legitimately leaves
        // a bracket open at the end of a line.
        let subgraph = "```mermaid\nflowchart TD\n  subgraph one [Group]\n    A --> B\n  end\n```"
        #expect(fixMermaid(subgraph) == subgraph)
    }

    @Test("a diagram type with no diagram under it is downgraded")
    func downgradesEmptyBody() {
        let empty = "```mermaid\nflowchart TD\n```"
        #expect(fixMermaid(empty) == "```text\nflowchart TD\n```")
    }

    @Test("a block the model never finished keeps its content")
    func downgradesUnterminatedBlock() {
        // Running out of tokens mid-diagram leaves no closing fence to rewrite.
        let cut = "text\n```mermaid\nflowchart TD\n  A[start"
        #expect(fixMermaid(cut) == "text\n```text\nflowchart TD\n  A[start")
    }

    @Test("fences that are not mermaid are never touched")
    func ignoresOtherFences() {
        let swift = "```swift\nlet x = [1, 2\n```"
        #expect(fixMermaid(swift) == swift)

        let plain = "no fences here\njust text"
        #expect(fixMermaid(plain) == plain)
    }

    @Test("repairNote runs both passes")
    func repairNoteComposesBothPasses() {
        // A callout to prefix and a diagram to downgrade, in one note.
        let raw = "> [!note] T\nbody\n\n```mermaid\nnot a diagram\n```"
        let fixed = repairNote(raw)
        #expect(fixed.contains("> body"))
        #expect(fixed.contains("```text"))
        #expect(!fixed.contains("```mermaid"))
    }
}

@Suite("Resource link repair")
struct FixResourceLinksTests {

    @Test("a guessed video link becomes a search for the named resource")
    func rewritesDirectVideoLinks() {
        // The failure this exists for: an invented video id, unfalsifiable at a
        // glance, dead when the note is read back months later.
        let line = "- **3Blue1Brown, Essence of Linear Algebra** — vectors. "
            + "[search](https://www.youtube.com/watch?v=fNk_zzaMoSs)"
        let fixed = fixResourceLinks(line)
        #expect(!fixed.contains("watch?v="))
        #expect(fixed.contains("https://www.google.com/search?q=3Blue1Brown+Essence+of+Linear+Algebra"))
        #expect(fixed.hasPrefix("- **3Blue1Brown, Essence of Linear Algebra** — vectors. "))
    }

    @Test("search URLs are left alone, whatever the site's parameter is called")
    func keepsSearchLinks() {
        // Khan's own parameter, seen in a real run. A search URL with a stale
        // parameter name lands on an empty search page; only a direct link can
        // dead-end, so only a direct link is rewritten.
        let khan = "- **Khan Academy** — drills. "
            + "[search](https://www.khanacademy.org/search?page_search_query=vector+intro)"
        #expect(fixResourceLinks(khan) == khan)

        let yt = "[search](https://www.youtube.com/results?search_query=strang+18.06)"
        #expect(fixResourceLinks(yt) == yt)

        let google = "[search](https://www.google.com/search?q=Lay+section+1.3)"
        #expect(fixResourceLinks(google) == google)
    }

    @Test("a DOI or bare article link is rewritten too")
    func rewritesOtherDirectLinks() {
        let doi = "- **Some Paper** — reading. [link](https://doi.org/10.1000/182)"
        let fixed = fixResourceLinks(doi)
        #expect(!fixed.contains("doi.org"))
        #expect(fixed.contains("search?q=Some+Paper"))
    }

    @Test("an image is left alone, not turned into a search")
    func ignoresImages() {
        let img = "![a diagram](https://example.com/fig.png)"
        #expect(fixResourceLinks(img) == img)
    }

    @Test("links inside code fences are never touched")
    func ignoresFencedLinks() {
        let fenced = "```\n[x](https://example.com/page)\n```"
        #expect(fixResourceLinks(fenced) == fenced)
    }

    @Test("notes without links round-trip exactly")
    func leavesPlainTextAlone() {
        let plain = "## Notes\n\n- a bullet\n- another [not a link] here\n"
        #expect(fixResourceLinks(plain) == plain)
    }

    @Test("two links on one line are both handled")
    func handlesMultipleLinksPerLine() {
        let both = "- **T** [a](https://www.google.com/search?q=ok) and "
            + "[b](https://example.com/direct)"
        let fixed = fixResourceLinks(both)
        #expect(fixed.contains("https://www.google.com/search?q=ok"))
        #expect(!fixed.contains("example.com"))
    }
}

/// `repairNote` over the shapes a real note actually contains.
///
/// Every line here is lifted from the note the real prompt produced for a real
/// M 340L lecture on 2026-08-24. The three passes each rewrite lines by pattern,
/// and the patterns they look for — `[`, `]`, `(`, `)`, backticks — occur all
/// over ordinary maths notes. This pins the damage they must not do.
@Suite("Repairing a real note")
struct RepairNoteTests {

    private let note = """
        > [!abstract] In one line
        > What a vector is, how to picture it in $\\mathbb{R}^2$, and the two operations.

        ## Notes

        ### Vectors as lists

        - $\\mathbb{R}$ = **the set of all real numbers**.
        - A vector $\\bar{v} = [v_1, v_2]$ is an ordered list.
        - Set-builder: $\\{ c\\bar{v} : c \\in \\mathbb{R} \\}$ is a line.

        | Convention | Rule | Note |
        |---|---|---|
        | Handwritten | $\\bar{v}$ — letter with a bar | What the lecturer writes |

        ## Resources

        - **Khan Academy** — drills. \
        [search](https://www.khanacademy.org/search?page_search_query=vector+intro)
        """

    @Test("maths, tables and callouts are carried through untouched")
    func leavesRealNoteAlone() {
        // The bracket-heavy lines are the point: LaTeX subscripts, set-builder
        // braces and table pipes all look like link or node syntax to a pass
        // that is not careful, and a note is unreadable if they are rewritten.
        #expect(repairNote(note) == note)
    }

    @Test("an unprefixed callout body is still repaired inside a real note")
    func stillFixesCallouts() {
        let broken = note.replacingOccurrences(
            of: "> What a vector is", with: "What a vector is")
        #expect(repairNote(broken) == note)
    }
}

@Suite("Note rendering")
struct NoteRendererTests {

    private let renderer = NoteRenderer()

    private func note(
        finalNotes: String? = nil,
        sections: [String] = ["- live material"],
        transcript: String = "raw words",
        duration: TimeInterval = 125,
        detectedCourse: String? = nil,
        confidence: Confidence? = nil
    ) -> LectureNote {
        LectureNote(
            date: "2026-09-02",
            course: "CS 314H",
            topic: "Binary search trees",
            sections: sections,
            finalNotes: finalNotes,
            transcript: transcript,
            duration: duration,
            detectedCourse: detectedCourse,
            detectionConfidence: confidence
        )
    }

    @Test("duration is reported in whole minutes, truncated")
    func durationInMinutes() {
        #expect(renderer.render(note()).contains("duration_min: 2\n"))
        // 3210s is 53.5 minutes: the one length that tells truncation from
        // rounding. Every note in the vault is rewritten through render and the
        // library sorts and labels on this key, so a drift to a rounding form
        // would silently relabel every lecture that is not a whole number of
        // minutes long.
        #expect(renderer.render(note(duration: 3_210)).contains("duration_min: 53\n"))
    }

    @Test("status flips to complete once the final pass lands")
    func statusTracksFinalNotes() {
        #expect(renderer.render(note()).contains("status: recording"))
        #expect(renderer.render(note(finalNotes: "## Summary")).contains("status: complete"))
    }

    @Test("final notes replace the live ones")
    func finalReplacesLive() {
        let rendered = renderer.render(note(finalNotes: "## Summary\n\nIt was about trees."))
        #expect(rendered.contains("It was about trees."))
        // Keeping both would double every fact in the note.
        #expect(!rendered.contains("- live material"))
        #expect(!rendered.contains("## Live notes"))
    }

    @Test("the placeholder stands in until the first live pass")
    func placeholderWhenEmpty() {
        let rendered = renderer.render(note(sections: []))
        #expect(rendered.contains("## Live notes"))
        #expect(rendered.contains("_Listening…_"))
    }

    @Test("the transcript is omitted when not wanted")
    func transcriptIsOptional() {
        #expect(renderer.render(note(), keepTranscript: true).contains("## Transcript"))
        #expect(!renderer.render(note(), keepTranscript: false).contains("## Transcript"))
        #expect(!renderer.render(note(), keepTranscript: false).contains("raw words"))
    }

    @Test("extra frontmatter is merged, in a stable order")
    func extraFrontmatter() throws {
        let rendered = renderer.render(
            note(),
            extraFrontmatter: ["source": "agent", "author": "toyeshh"]
        )
        #expect(rendered.contains("source: agent"))
        #expect(rendered.contains("author: toyeshh"))
        // Sorted by key, so an unchanged note renders byte-identically.
        let author = try #require(rendered.range(of: "author: toyeshh"))
        let source = try #require(rendered.range(of: "source: agent"))
        #expect(author.lowerBound < source.lowerBound)
    }

    @Test("a low-confidence guess is flagged in the note itself")
    func lowConfidenceWarning() {
        let rendered = renderer.render(note(detectedCourse: "CS 429", confidence: .low))
        #expect(rendered.contains("detected_course: CS 429"))
        #expect(rendered.contains("detection_confidence: low"))
        #expect(rendered.contains("> [!warning] Course not identified confidently"))
        #expect(rendered.contains("> Best guess was **CS 429**."))

        // A confident guess must not nag.
        let confident = renderer.render(note(detectedCourse: "CS 429", confidence: .high))
        #expect(!confident.contains("[!warning]"))
    }

    @Test("the header carries course and date")
    func headerLine() {
        let rendered = renderer.render(note())
        #expect(rendered.hasPrefix("---\ntitle: \"Binary search trees\"\n"))
        #expect(rendered.contains("**CS 314H** · 2026-09-02"))
        #expect(rendered.contains("  - cs-314h"))
    }
}

@Suite("Prompts")
struct PromptsTests {

    @Test("the system prompts survived the port intact")
    func systemPromptsAreIntact() {
        #expect(!Prompts.live.isEmpty)
        #expect(!Prompts.final.isEmpty)
        #expect(Prompts.live.contains("You take live lecture notes."))
        #expect(Prompts.live.contains("`> [!important] Likely on exam`"))
        #expect(Prompts.live.contains("\"LIAT\" -> \"LIATE\""))
        #expect(Prompts.final.contains("You write the definitive study notes"))
        #expect(Prompts.final.contains("`> [!abstract] In one line`"))
        #expect(Prompts.final.contains("| Term | Definition |"))
        #expect(Prompts.final.contains("$O(\\log n)$"))
    }

    /// The one rule in the Resources section that cannot be relaxed.
    ///
    /// `ClaudeRunner` passes `--tools ""`, so the model has no way to check that
    /// a URL resolves. A `watch?v=` link is a guessed video id, and a student
    /// following it months later finds nothing. Search URLs cannot 404.
    @Test("both prompts forbid direct links and ask for search URLs")
    func promptsAskForSearchLinks() {
        for prompt in [Prompts.final, Prompts.reading] {
            #expect(prompt.contains("`## Resources`"))
            #expect(prompt.contains("youtube.com/results?search_query="))
            #expect(prompt.contains("NEVER write a"))
        }
    }

    @Test("both prompts gate diagrams rather than inviting them")
    func promptsGateDiagrams() {
        for prompt in [Prompts.final, Prompts.reading] {
            #expect(prompt.contains("```mermaid"))
            #expect(prompt.contains("Most lectures deserve none."))
        }
    }

    @Test("the chunk prompt sends only the tail of the notes")
    func chunkPromptTruncatesContext() {
        let long = String(repeating: "x", count: 5000) + "TAIL"
        let prompt = NoteWriterPrompts.summariseChunk(newText: "new words", notesSoFar: long)
        #expect(prompt.contains("TAIL"))
        #expect(prompt.contains("new words"))
        #expect(prompt.count < 2500)

        let first = NoteWriterPrompts.summariseChunk(newText: "new words", notesSoFar: "")
        #expect(first.contains("(none yet)"))
    }

    @Test("the final prompt names the course")
    func finalPromptCarriesCourse() {
        let prompt = NoteWriterPrompts.finalNotes(transcript: "words", course: "CS 314H")
        #expect(prompt.hasPrefix("Course: CS 314H"))
        #expect(prompt.contains("Full lecture transcript:\nwords"))
    }
}

@Suite("Rendering a reading")
struct ReadingRenderTests {

    private let renderer = NoteRenderer()

    private func reading(source: NoteSource) -> LectureNote {
        LectureNote(
            date: "2026-09-02",
            course: "CS 314H",
            topic: "Dynamic programming",
            finalNotes: "## Summary\n\nSubproblems.",
            // A reading never carries one, but the field exists and a stray
            // value must not reach the file.
            transcript: "should not appear",
            duration: 3_180,
            source: source)
    }

    @Test("a PDF is typed as a reading and records where it came from")
    func rendersPDFFrontmatter() {
        let note = reading(
            source: .pdf(file: URL(fileURLWithPath: "/vault/_Inbox/dp notes.pdf"),
                         pages: 24, ocr: false))
        let out = renderer.render(note, keepTranscript: true)

        #expect(out.contains("\ntype: reading\n"))
        #expect(out.contains("\nsource: \"/vault/_Inbox/dp notes.pdf\"\n"))
        #expect(out.contains("\npages: 24\n"))
        #expect(out.contains("\n  - reading\n"))
        #expect(out.contains("\n  - cs-314h\n"))
    }

    @Test("a reading has no duration, because it has no length")
    func omitsDuration() {
        // Zero is a claim about the material. Absence is a claim about the file,
        // which is the true one — and the library reads this key.
        let out = renderer.render(
            reading(source: .web(page: URL(string: "https://example.com/dp")!, siteTitle: "DP")),
            keepTranscript: true)
        #expect(!out.contains("duration_min"))
    }

    @Test("a reading never carries a transcript section")
    func neverWritesTranscript() {
        // The source is on disk or at a URL recorded in the frontmatter.
        // Embedding it would double the vault and make the note unreadable.
        let out = renderer.render(
            reading(source: .pdf(file: URL(fileURLWithPath: "/a.pdf"), pages: 2, ocr: false)),
            keepTranscript: true)
        #expect(!out.contains("## Transcript"))
        #expect(!out.contains("should not appear"))
    }

    @Test("OCR is recorded only when it was used")
    func recordsOCROnlyWhenUsed() {
        // Worth knowing when reading the note back: OCR text has errors that
        // text-layer extraction does not.
        let scanned = renderer.render(
            reading(source: .pdf(file: URL(fileURLWithPath: "/a.pdf"), pages: 2, ocr: true)),
            keepTranscript: true)
        let clean = renderer.render(
            reading(source: .pdf(file: URL(fileURLWithPath: "/a.pdf"), pages: 2, ocr: false)),
            keepTranscript: true)
        #expect(scanned.contains("\nocr: true\n"))
        #expect(!clean.contains("ocr:"))
    }

    @Test("a web reading records its URL and no page count")
    func rendersWebFrontmatter() {
        let out = renderer.render(
            reading(source: .web(page: URL(string: "https://example.com/dp?a=1")!,
                                 siteTitle: "DP")),
            keepTranscript: true)
        #expect(out.contains("\nsource: \"https://example.com/dp?a=1\"\n"))
        #expect(!out.contains("pages:"))
    }

    @Test("a quote or a backslash in a filename is escaped")
    func escapesQuotesAndBackslashes() {
        // Both are legal in a macOS filename, and either one raw ends the
        // scalar early — which makes Obsidian drop the whole frontmatter block,
        // not merely the key it appears in.
        let out = renderer.render(
            reading(source: .pdf(file: URL(fileURLWithPath: #"/vault/_Inbox/a "week 3" \ok.pdf"#),
                                 pages: 2, ocr: false)),
            keepTranscript: true)
        #expect(out.contains(#"source: "/vault/_Inbox/a \"week 3\" \\ok.pdf""#))
    }

    @Test("a line break in a filename is escaped, not folded into a space")
    func escapesLineBreaks() {
        // The quiet one. A raw newline inside a double-quoted scalar is folded
        // to a space by every YAML parser, so nothing errors — the note simply
        // records a path that does not exist, and the only way back to the
        // source is gone.
        let out = renderer.render(
            reading(source: .pdf(file: URL(fileURLWithPath: "/vault/_Inbox/week 3\nnotes.pdf"),
                                 pages: 2, ocr: false)),
            keepTranscript: true)
        #expect(out.contains(#"source: "/vault/_Inbox/week 3\nnotes.pdf""#))
    }

    @Test("a quote in the topic is escaped as well as one in the source")
    func escapesQuotesInTitle() {
        // `LectureActions.rerun` rebuilds a note from the title it read off
        // disk, so a hand-edited title is an input to this line. Escaping only
        // `source:` would leave the same failure one line above it.
        var note = reading(source: .pdf(file: URL(fileURLWithPath: "/a.pdf"), pages: 2, ocr: false))
        note.topic = #"Trees "and" graphs"#
        #expect(renderer.render(note, keepTranscript: true)
            .contains(#"title: "Trees \"and\" graphs""#))
    }
}
