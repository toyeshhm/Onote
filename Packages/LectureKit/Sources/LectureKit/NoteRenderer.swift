import Foundation

/// Turning transcript text into an Obsidian note: the prompts that ask for it,
/// the repair pass over what comes back, and the markdown file itself.

// MARK: - System prompts

/// The two system prompts, tuned against real lectures. Wording here is
/// load-bearing — the structure of every note follows from it, so change these
/// only with transcripts to test against.
public enum Prompts {
    public static let live = """
        You take live lecture notes. You receive a rough speech-to-text \
        transcript chunk from a university lecture, plus the notes so far.

        Extend the notes with the new material. Rules:
        - Output ONLY markdown notes. No preamble, no "here are the notes", no closing remarks.
        - Do NOT restate or rewrite the existing notes; output only what is new.
        - Use `- ` bullets, one idea each, about 20 words at most. Anything longer is two \
        bullets or a parent with sub-bullets nested under it. Bold key terms on first use: **term**.
        - Write maths as LaTeX in $...$ or $$...$$.
        - The transcript is ASR output and contains errors. Silently fix obvious \
        mishearings from context (e.g. "v due" -> "v du", "LIAT" -> "LIATE").
        - If the lecturer signals something is examinable, mark it `> [!important] Likely on exam`.
        - If a chunk is filler (admin, silence, tangent) output nothing at all.
        """

    public static let `final` = """
        You write the definitive study notes for one university lecture, \
        from its full speech-to-text transcript. These replace the student's own notes, so be \
        thorough and well organised.

        Output ONLY markdown -- no preamble, no closing remarks, and do NOT wrap it in a code \
        fence. Do NOT write a top-level `# ` heading; the note already has a title.

        Structure, in this order:

        `> [!abstract] In one line`
        A single sentence naming what the lecture was actually about. EVERY line of a
        callout must begin with `> `, including the body line under the header.

        `## Summary`
        3-5 bullets of what was covered and why it matters. One point per bullet.

        `## Notes`
        The substance, under `### ` topic headings that follow the lecture's real structure. \
        Bullets, not prose paragraphs -- and a bullet is not a paragraph with a dash on the \
        front. ONE idea per bullet, at most about 20 words, so it can be taken in at a glance. \
        A bullet needing more than that is two bullets, or a short parent with the detail \
        nested under it -- split it, never let it run on. Nest freely: depth is what makes \
        notes skimmable. Bold each key term on first use. Use numbered lists for anything \
        sequential (algorithms, procedures, proofs). Use a \
        markdown table when comparing three or more things across the same dimensions. Put \
        worked examples in ```code fences``` when they are code, or in $$display maths$$ when \
        they are derivations. Where the thing being \
        taught IS a structure -- a branching process, a hierarchy, a state machine, a sequence \
        of interactions -- draw it as a ```mermaid fence, which Obsidian renders. Gate this \
        hard: never a diagram to decorate a section, never one that restates a list you already \
        wrote, and never for continuous mathematics, where a vector, a curve or a geometric \
        argument belongs in LaTeX. Most lectures deserve none. Keep node labels short and free \
        of brackets, quotes, LaTeX and line breaks, all of which break the render.

        `## Key terms`
        A markdown table: `| Term | Definition |`. Only terms actually introduced in this lecture.

        `## Likely exam material`
        Anything the lecturer flagged, emphasised, repeated, or told students to practise. Quote \
        their phrasing where it was explicit. Omit this whole heading if there was nothing.

        `## Open questions`
        Threads left unresolved or explicitly deferred to a later lecture. Omit if none.

        `## Resources`
        3-5 places to go and actually learn this material, best first. Name the specific thing: \
        the channel AND the series, the course number AND the lecture, the textbook AND the \
        section. "Search YouTube for vectors" is useless and does not count. Give one line on \
        what each covers and why it earns a place. Link each as \
        `[search](https://www.youtube.com/results?search_query=words+joined+by+plus)` for video \
        or `[search](https://www.google.com/search?q=words+joined+by+plus)` for anything else. \
        The URL must ALWAYS be one of those two search forms. NEVER write a \
        `youtube.com/watch?v=` link, a video id, a DOI, or any other direct URL: you have no \
        way to check whether it is live, and a dead link sends a student nowhere. Use only \
        resources you are confident exist and are widely known. Omit this whole heading if the \
        lecture was administrative or you have nothing specific worth naming.

        Rules:
        - The transcript is ASR output with errors. Silently correct obvious mishearings from \
        context; never quote a garbled phrase as if it were correct.
        - Write ALL maths as LaTeX: $O(\\log n)$, not "O of log n".
        - If the transcript is too short or too garbled to support a section, omit that section \
        rather than padding it. Never invent content that is not in the transcript.
        """

    /// The reading counterpart of ``final``.
    ///
    /// Same skeleton, two deliberate differences: no ASR-repair rules, because
    /// the text is not speech and telling the model to fix mishearings makes it
    /// rewrite correct text; and no "Likely exam material", because a lecturer
    /// flags things out loud and a document does not — keeping that heading is
    /// an invitation to invent emphasis.
    public static let reading = """
        You write the definitive study notes for one piece of university course material \
        — a PDF, a chapter, a set of slides, or a web page. These replace the student's own \
        notes, so be thorough and well organised.

        Output ONLY markdown -- no preamble, no closing remarks, and do NOT wrap it in a code \
        fence. Do NOT write a top-level `# ` heading; the note already has a title.

        Structure, in this order:

        `> [!abstract] In one line`
        A single sentence naming what this material is actually about. EVERY line of a
        callout must begin with `> `, including the body line under the header.

        `## Summary`
        3-5 bullets of what it covers and why it matters. One point per bullet.

        `## Notes`
        The substance, under `### ` topic headings that follow the material's real structure. \
        Bullets, not prose paragraphs -- and a bullet is not a paragraph with a dash on the \
        front. ONE idea per bullet, at most about 20 words, so it can be taken in at a glance. \
        A bullet needing more than that is two bullets, or a short parent with the detail \
        nested under it -- split it, never let it run on. Nest freely: depth is what makes \
        notes skimmable. Bold each key term on first use. Use numbered lists for anything \
        sequential (algorithms, procedures, proofs). Use a \
        markdown table when comparing three or more things across the same dimensions. Put \
        worked examples in ```code fences``` when they are code, or in $$display maths$$ when \
        they are derivations. Where the thing being \
        taught IS a structure -- a branching process, a hierarchy, a state machine, a sequence \
        of interactions -- draw it as a ```mermaid fence, which Obsidian renders. Gate this \
        hard: never a diagram to decorate a section, never one that restates a list you already \
        wrote, and never for continuous mathematics, where a vector, a curve or a geometric \
        argument belongs in LaTeX. Most lectures deserve none. Keep node labels short and free \
        of brackets, quotes, LaTeX and line breaks, all of which break the render.

        `## Key terms`
        A markdown table: `| Term | Definition |`. Only terms actually introduced here.

        `## Open questions`
        Threads the material leaves unresolved, or explicitly defers. Omit if none.

        `## Resources`
        3-5 places to go and actually learn this material, best first. Name the specific thing: \
        the channel AND the series, the course number AND the lecture, the textbook AND the \
        section. "Search YouTube for vectors" is useless and does not count. Give one line on \
        what each covers and why it earns a place. Link each as \
        `[search](https://www.youtube.com/results?search_query=words+joined+by+plus)` for video \
        or `[search](https://www.google.com/search?q=words+joined+by+plus)` for anything else. \
        The URL must ALWAYS be one of those two search forms. NEVER write a \
        `youtube.com/watch?v=` link, a video id, a DOI, or any other direct URL: you have no \
        way to check whether it is live, and a dead link sends a student nowhere. Use only \
        resources you are confident exist and are widely known. Omit this whole heading if the \
        lecture was administrative or you have nothing specific worth naming.

        Rules:
        - Write ALL maths as LaTeX: $O(\\log n)$, not "O of log n".
        - The text may have been extracted from a PDF or stripped from a web page, so it can \
        carry running heads, page numbers, or navigation fragments. Ignore them; never treat \
        them as content.
        - If the material is too short or too fragmentary to support a section, omit that \
        section rather than padding it. Never invent content that is not in the source.
        """
}

// MARK: - User prompts

/// The per-call user prompts. Both models return markdown that must be passed
/// through `fixCallouts` before it reaches a note — the prompt asks for prefixed
/// callout bodies and does not reliably get them.
public enum NoteWriterPrompts {
    public static func summariseChunk(newText: String, notesSoFar: String) -> String {
        // Only the tail of the notes is sent: enough for the model to avoid
        // repeating itself, without re-billing the whole lecture every pass.
        let context = notesSoFar.isEmpty ? "(none yet)" : String(notesSoFar.suffix(2000))
        return """
            Notes so far (for context, do not repeat):
            \(context)

            New transcript chunk:
            \(newText)
            """
    }

    public static func finalNotes(transcript: String, course: String) -> String {
        """
        Course: \(course)

        Full lecture transcript:
        \(transcript)
        """
    }

    public static func readingNotes(text: String, course: String, source: String) -> String {
        """
        Course: \(course)
        Source: \(source)

        Material:
        \(text)
        """
    }
}

// MARK: - Callout repair

/// Prefix callout continuation lines with `> `.
///
/// Obsidian only renders a line as part of a callout if it starts with `>`.
/// Models reliably emit the `> [!note] Title` header and then an unprefixed
/// body line, which silently renders outside the box. Cheaper to repair here
/// than to keep tightening the prompt.
public func fixCallouts(_ markdown: String) -> String {
    var out: [String] = []
    var inCallout = false
    var inFence = false

    // Split rather than splitlines: keeping empty trailing components makes the
    // pass exactly round-trip a string it has nothing to change.
    for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
        // A fence line is never callout body — an unprefixed fence sits outside
        // the box, so it both closes the callout and passes through untouched.
        // Checking it before the callout branch is what stops the *closing*
        // fence being rewritten to `> ~~~` while a callout is still open.
        let fence = isFence(line)
        if fence {
            inFence.toggle()
            inCallout = false
        }
        if inFence || fence {
            out.append(String(line))
            continue
        }
        if isCalloutHeader(line) {
            inCallout = true
        } else if inCallout {
            let body = line.drop(while: \.isWhitespace)
            if body.isEmpty {
                inCallout = false  // a blank line closes the callout
            } else if !body.hasPrefix(">") {
                out.append("> \(line)")
                continue
            }
        }
        out.append(String(line))
    }
    return out.joined(separator: "\n")
}

/// Make a value safe inside a double-quoted YAML scalar.
///
/// Four characters can end one early, and none of them is exotic: a quote or a
/// backslash in a filename is ordinary, and macOS accepts a line break in one
/// too. A stray quote produces frontmatter Obsidian cannot parse, which hides
/// the whole note's metadata. A stray line break is quieter and worse — YAML
/// folds it into a space, so the file parses cleanly and the note's only route
/// back to its source now names a path that does not exist.
func yamlSafe(_ raw: String) -> String {
    raw
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
        .replacingOccurrences(of: "\n", with: "\\n")
        .replacingOccurrences(of: "\r", with: "\\r")
}

// MARK: - Mermaid repair

/// The diagram keywords Mermaid accepts on a block's first line.
///
/// Listed rather than pattern-matched: an unknown word here costs a diagram its
/// render, and a pattern loose enough to admit every real type admits every
/// typo too.
private let mermaidDiagramTypes = [
    "flowchart", "graph", "sequenceDiagram", "stateDiagram-v2", "stateDiagram",
    "classDiagram", "erDiagram", "journey", "gantt", "pie", "mindmap", "timeline",
    "gitGraph", "quadrantChart", "xychart-beta", "block-beta", "sankey-beta",
    "requirementDiagram", "C4Context",
]

/// Downgrade a malformed ```mermaid block to a plain fence.
///
/// Obsidian renders Mermaid natively, and renders a *broken* block as a red
/// "Error parsing Mermaid" box with the content hidden inside it. These notes
/// are read back months later and a term of them is a lot of red, so a block
/// that fails the check becomes a `text` fence instead: the content stays
/// visible and readable, and the note stays quiet.
///
/// This is a shape check, not a Mermaid parser. It catches what a model actually
/// gets wrong — an unknown diagram type, an unclosed node label, an empty block
/// — and nothing subtler; a well-shaped diagram Mermaid still rejects reaches
/// the vault exactly as before.
///
/// ponytail: three heuristics, no dependency. Swap in a real parse only if error
/// boxes actually turn up in the vault.
public func fixMermaid(_ markdown: String) -> String {
    var out: [String] = []
    var block: [String]?
    var opener = ""

    for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
        guard block != nil else {
            if isMermaidOpener(line) {
                block = []
                opener = String(line)
            } else {
                out.append(String(line))
            }
            continue
        }
        if isFence(line) {
            let body = block ?? []
            let fence = opener.replacingOccurrences(of: "mermaid", with: "text")
            out.append(mermaidLooksRenderable(body) ? opener : fence)
            out.append(contentsOf: body)
            out.append(String(line))
            block = nil
            continue
        }
        block?.append(String(line))
    }

    // An unterminated block is the model running out of tokens mid-diagram. It
    // cannot render, and it has no closing fence to rewrite, so the opener is
    // downgraded and the partial content kept.
    if let body = block {
        out.append(opener.replacingOccurrences(of: "mermaid", with: "text"))
        out.append(contentsOf: body)
    }
    return out.joined(separator: "\n")
}

/// Query parameters that make a URL a search rather than a destination.
///
/// The distinction is the whole point. A search URL with a stale parameter name
/// degrades to a site's empty search page; a direct URL with a guessed id is a
/// dead end. Only the second kind can send a student nowhere.
private let searchQueryKeys = [
    "q=", "query=", "search=", "search_query=", "page_search_query=", "k=", "text=",
]

/// Rewrite any link that is not a search into one that is.
///
/// `ClaudeRunner` passes `--tools ""`, so the model writing these notes cannot
/// check that a URL resolves. Asked for a video it will happily produce a
/// `watch?v=` link with an invented id — the single most hallucination-prone
/// thing it could be asked for, and unfalsifiable at a glance months later when
/// the note is read. The prompt forbids it; measured against a real lecture the
/// prompt alone did not hold, so the invariant is enforced here instead.
///
/// A bad link keeps its line's descriptive text — the resource is named in bold
/// and that naming is the part with the value — and becomes a Google search for
/// that name, which cannot dead-end.
public func fixResourceLinks(_ markdown: String) -> String {
    var out: [String] = []
    var inFence = false

    for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
        if isFence(line) { inFence.toggle() }
        guard !inFence, line.contains("](http") else {
            out.append(String(line))
            continue
        }
        out.append(rewriteBadLinks(in: String(line)))
    }
    return out.joined(separator: "\n")
}

/// The bold run naming the resource, which is what a search should look for.
///
/// Falls back to the link text, then to the line: a line with no bold on it is
/// not the shape the prompt asks for, and a search for its prose still lands
/// somewhere nearer than a dead video id.
private func searchTerms(for line: String, linkText: String) -> String {
    let bold = line.components(separatedBy: "**")
    let name = bold.count >= 3 ? bold[1] : (linkText.isEmpty ? line : linkText)
    let words =
        name
        .replacingOccurrences(of: "*", with: " ")
        .replacingOccurrences(of: "$", with: " ")
        .replacingOccurrences(of: "\\", with: " ")
        .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        .prefix(12)
    return words.joined(separator: "+")
}

private func rewriteBadLinks(in line: String) -> String {
    var result = ""
    var rest = Substring(line)

    while let open = rest.firstIndex(of: "["),
        // `![alt](src)` is an image, not a link. Rewriting its source to a
        // search URL replaces the picture with a broken one.
        open == rest.startIndex || rest[rest.index(before: open)] != "!",
        let close = rest[open...].firstIndex(of: "]"),
        rest.index(after: close) < rest.endIndex,
        rest[rest.index(after: close)] == "(",
        let end = rest[close...].firstIndex(of: ")")
    {
        let urlStart = rest.index(close, offsetBy: 2)
        let url = String(rest[urlStart..<end])
        let text = String(rest[rest.index(after: open)..<close])

        result += rest[..<open]
        if url.hasPrefix("http"), !searchQueryKeys.contains(where: { url.contains($0) }) {
            let terms = searchTerms(for: line, linkText: text)
            result += "[search](https://www.google.com/search?q=\(terms))"
        } else {
            result += rest[open...end]
        }
        rest = rest[rest.index(after: end)...]
    }
    return result + rest
}

/// Both passes a final note needs, in the order they have to run.
///
/// One function rather than two calls at each site: there are three places a
/// final note is written and a fourth that only wants callouts, which is exactly
/// the shape where one site quietly ends up missing a pass.
public func repairNote(_ markdown: String) -> String {
    fixResourceLinks(fixMermaid(fixCallouts(markdown)))
}

private func isMermaidOpener(_ line: Substring) -> Bool {
    let s = line.drop(while: \.isWhitespace)
    guard s.hasPrefix("```") || s.hasPrefix("~~~") else { return false }
    return s.dropFirst(3).drop(while: \.isWhitespace).lowercased().hasPrefix("mermaid")
}

/// Three cheap checks, each one an error seen from a model rather than a guess.
private func mermaidLooksRenderable(_ body: [String]) -> Bool {
    // A diagram type has to come first: Mermaid reads it to pick a renderer, and
    // without one there is nothing to render whatever follows.
    guard let first = body.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    else { return false }
    let head = first.trimmingCharacters(in: .whitespaces)
    guard mermaidDiagramTypes.contains(where: { head.hasPrefix($0) }) else { return false }

    // Node labels are bracketed, and an unclosed one swallows the rest of the
    // diagram. Counted across the block, not per line: `flowchart` subgraphs and
    // `mindmap` nodes legitimately leave a bracket open at a line's end.
    for pair in [("[", "]"), ("(", ")"), ("{", "}")] {
        let opens = body.reduce(0) { $0 + $1.filter { String($0) == pair.0 }.count }
        let closes = body.reduce(0) { $0 + $1.filter { String($0) == pair.1 }.count }
        if opens != closes { return false }
    }

    // A type line on its own draws nothing.
    return body.contains {
        let t = $0.trimmingCharacters(in: .whitespaces)
        return !t.isEmpty && t != head
    }
}

private func isFence(_ line: Substring) -> Bool {
    let s = line.drop(while: \.isWhitespace)
    return s.hasPrefix("```") || s.hasPrefix("~~~")
}

/// Matches `> [!name]`, the only form Obsidian treats as opening a callout.
private func isCalloutHeader(_ line: Substring) -> Bool {
    var s = line.drop(while: \.isWhitespace)
    guard s.first == ">" else { return false }
    s = s.dropFirst().drop(while: \.isWhitespace)
    guard s.hasPrefix("[!") else { return false }
    s = s.dropFirst(2)
    let name = s.prefix { $0.isASCII && $0.isLetter }
    return !name.isEmpty && s.dropFirst(name.count).first == "]"
}

// MARK: - The file

public struct NoteRenderer: Sendable {
    public init() {}

    /// Rebuild the whole markdown file from current state.
    public func render(
        _ note: LectureNote,
        keepTranscript: Bool = true,
        extraFrontmatter: [String: String] = [:]
    ) -> String {
        var front = [
            "---",
            // Escaped for the same reason `source:` is: the topic reaches here
            // from a note already on disk as well as from the detector, and a
            // hand-edited title with a quote in it would take the whole
            // frontmatter block down with it, not just this key.
            "title: \"\(yamlSafe(note.topic))\"",
            "course: \(note.course)",
            "date: \(note.date)",
        ]
        switch note.source {
        case .lecture:
            front.append("type: lecture")
            front.append("duration_min: \(Int(note.duration / 60))")
        case .pdf(let file, let pages, let ocr):
            front.append("type: reading")
            // Quoted: a vault path legitimately contains a colon or a `#`, both
            // of which end a bare YAML scalar early and silently truncate it.
            front.append("source: \"\(yamlSafe(file.path(percentEncoded: false)))\"")
            front.append("pages: \(pages)")
            // Only when true. OCR text carries recognition errors that a text
            // layer does not, and a reader of the note deserves to know which
            // they are looking at — but `ocr: false` on every clean PDF is noise.
            if ocr { front.append("ocr: true") }
        case .web(let page, _):
            front.append("type: reading")
            front.append("source: \"\(yamlSafe(page.absoluteString))\"")
        }
        front.append("status: \(note.finalNotes != nil ? "complete" : "recording")")
        if let detected = note.detectedCourse {
            front.append("detected_course: \(detected)")
            front.append("detection_confidence: \(note.detectionConfidence?.rawValue ?? "unknown")")
        }
        // Sorted, because a dictionary's order would otherwise make every write
        // of an unchanged note look like a change to Obsidian and to git.
        for key in extraFrontmatter.keys.sorted() {
            front.append("\(key): \(extraFrontmatter[key] ?? "")")
        }
        front += [
            "tags:",
            "  - \(note.source.isReading ? "reading" : "lecture")",
            "  - \(note.course.lowercased().replacingOccurrences(of: " ", with: "-"))",
            "---",
            "",
        ]

        var body = ["# \(note.topic)", "", "**\(note.course)** · \(note.date)", ""]
        if let detected = note.detectedCourse, note.detectionConfidence == .low {
            body += [
                "> [!warning] Course not identified confidently",
                "> Best guess was **\(detected)**. Move this note into"
                    + " the right course folder and delete this callout.",
                "",
            ]
        }
        if let finalNotes = note.finalNotes {
            // The final pass replaces the live sections rather than appending to
            // them; the same ground is covered better.
            body += [finalNotes, ""]
        } else {
            let live = note.liveNotes
            body += ["## Live notes", "", live.isEmpty ? "_Listening…_" : live, ""]
        }
        if keepTranscript, !note.transcript.isEmpty, !note.source.isReading {
            body += ["---", "", "## Transcript", "", note.transcript, ""]
        }
        return front.joined(separator: "\n") + body.joined(separator: "\n")
    }
}
