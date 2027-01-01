import Foundation
import Testing

@testable import LectureKit

/// Finding the CLI, against a throwaway home directory and a real shell.
@Suite struct ClaudeLocateTests {
    let home: URL

    init() throws {
        home = URL.temporaryDirectory.appending(path: "onote-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    @discardableResult
    func install(_ relative: String) throws -> URL {
        let url = home.appending(path: relative)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    @Test(arguments: [
        ".local/bin/claude", ".claude/local/claude", ".npm-global/bin/claude",
        ".volta/bin/claude", ".bun/bin/claude",
    ])
    func findsEachInstallLocationUnderHome(relative: String) throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let expected = try install(relative)

        #expect(ClaudeRunner.locate(home: home, systemDirectories: [])?.path == expected.path)
    }

    @Test func findsNothingInAnEmptyHome() {
        defer { try? FileManager.default.removeItem(at: home) }

        #expect(ClaudeRunner.locate(home: home, systemDirectories: []) == nil)
    }

    /// nvm adds itself in `.zshrc`, which only an interactive shell reads.
    @Test(.timeLimit(.minutes(1)), arguments: [".zprofile", ".zshrc"])
    func asksTheLoginShell(startupFile: String) async throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let expected = try install(".nvm/versions/node/v22/bin/claude")
        try "echo noise from a startup file\nexport PATH=\"\(expected.deletingLastPathComponent().path):$PATH\"\n"
            .write(to: home.appending(path: startupFile), atomically: true, encoding: .utf8)

        let found = await ClaudeRunner.askShell(
            URL(fileURLWithPath: "/bin/zsh"), environment: ["HOME": home.path, "ZDOTDIR": home.path])

        #expect(found?.path == expected.path)
    }

    @Test(.timeLimit(.minutes(1)))
    func givesUpOnAShellThatHangs() async throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try "sleep 30\n".write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        let started = Date()

        let found = await ClaudeRunner.askShell(
            URL(fileURLWithPath: "/bin/zsh"),
            environment: ["HOME": home.path, "ZDOTDIR": home.path],
            timeout: 1)

        #expect(found == nil)
        #expect(Date().timeIntervalSince(started) < 10)
    }

    /// An npm install is a node script, so node has to be on the path too.
    @Test func environmentReachesNodeInTheUsualPlaces() {
        defer { try? FileManager.default.removeItem(at: home) }
        let env = ClaudeRunner.environment(for: home.appending(path: ".npm-global/bin/claude"))

        #expect(env["PATH"]?.contains(":/opt/homebrew/bin:/usr/local/bin:") == true)
    }
}
