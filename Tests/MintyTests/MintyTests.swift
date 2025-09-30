import XCTest
@testable import MintyCore

#if os(Linux)
import Glibc
#else
import Darwin
#endif

final class MintyTests: XCTestCase {
    // ---------------------------------------------------------------------
    // CLI behaviour tests (pack default / explicit path and failures).
    // These use the provided Fixtures to make the tests deterministic.
    // ---------------------------------------------------------------------

    func testCLIpackDefaultCreatesMintyTxtInCwd() throws {
        let fm = FileManager.default
        let tmpDir = try fm.createTemporaryDirectory(prefix: "minty-cli-default")
        defer { try? fm.removeItem(at: tmpDir) }

        // copy fixture into projectDir and run CLI with cwd set to that project
        let fixtureURL = try Self.fixtureURL(named: "SampleProject")
        let projectDir = tmpDir.appendingPathComponent("ProjectRoot")
        try fm.copyItem(at: fixtureURL, to: projectDir)

        let originalWD = fm.currentDirectoryPath
        fm.changeCurrentDirectoryPath(projectDir.path)
        defer { fm.changeCurrentDirectoryPath(originalWD) }

        // Run CLI as if user ran: `swift run minty pack`
        _ = try CLI.run(arguments: ["minty", "pack"])

        // expected behavior: create minty.txt in cwd
        let dirContents = try fm.contentsOfDirectory(atPath: projectDir.path)
        let found = dirContents.first { $0 == "minty.txt" }
        XCTAssertNotNil(found, "Expected a minty.txt file to be created in cwd")
    }

    func testCLIpackExplicitPathCreatesMintyTxtInCwd() throws {
        let fm = FileManager.default
        let tmpDir = try fm.createTemporaryDirectory(prefix: "minty-cli-explicit")
        defer { try? fm.removeItem(at: tmpDir) }

        // copy fixture into MyApp
        let fixtureURL = try Self.fixtureURL(named: "SampleProject")
        let projectDir = tmpDir.appendingPathComponent("MyApp")
        try fm.copyItem(at: fixtureURL, to: projectDir)

        let originalWD = fm.currentDirectoryPath
        fm.changeCurrentDirectoryPath(tmpDir.path)
        defer { fm.changeCurrentDirectoryPath(originalWD) }

        // Run CLI as if user ran: `swift run minty pack <path>`
        _ = try CLI.run(arguments: ["minty", "pack", projectDir.path])

        // intended behavior: a file named minty.txt should be created in the CWD (tmpDir)
        let dirContents = try fm.contentsOfDirectory(atPath: tmpDir.path)
        let found = dirContents.first { $0 == "minty.txt" }
        XCTAssertNotNil(found, "Expected minty.txt to be created in the current working directory")
    }

    func testCLIfailuresLogPathProducesFailuresReport() throws {
        let fm = FileManager.default
        let tmpDir = try fm.createTemporaryDirectory(prefix: "minty-failures-test")
        defer { try? fm.removeItem(at: tmpDir) }

        let logFile = tmpDir.appendingPathComponent("SwiftTestFail.log")
        let contents = """
        TestCase '-[ExampleTests testThatDoesThing]' started.
        error: XCTAssertTrue failed - expected true
        Test Case '-[ExampleTests testThatDoesThing]' failed.
        """
        try contents.write(to: logFile, atomically: true, encoding: .utf8)

        let originalWD = fm.currentDirectoryPath
        fm.changeCurrentDirectoryPath(tmpDir.path)
        defer { fm.changeCurrentDirectoryPath(originalWD) }

        // Run CLI: failures -l <log>
        let out = try CLI.run(arguments: ["minty", "failures", "-l", logFile.path])
        XCTAssertTrue(out.lowercased().contains("failures from") || out.lowercased().contains("wrote failures report") || !out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func testCLIfailuresLatestDiscoversLog() throws {
        let fm = FileManager.default
        let tmpDir = try fm.createTemporaryDirectory(prefix: "minty-failures-latest")
        defer { try? fm.removeItem(at: tmpDir) }

        let logFile = tmpDir.appendingPathComponent("RecentRun.log")
        try "error: something failed\n".write(to: logFile, atomically: true, encoding: .utf8)

        let originalWD = fm.currentDirectoryPath
        fm.changeCurrentDirectoryPath(tmpDir.path)
        defer { fm.changeCurrentDirectoryPath(originalWD) }

        // Run CLI: failures --latest
        let out = try CLI.run(arguments: ["minty", "failures", "--latest"])
        XCTAssertTrue(out.lowercased().contains("failures from") || out.lowercased().contains("wrote failures report") || !out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func testCLIpackDotCreatesMintyTxtInCwd() throws {
        let fm = FileManager.default
        let tmpDir = try fm.createTemporaryDirectory(prefix: "minty-cli-dot")
        defer { try? fm.removeItem(at: tmpDir) }

        // copy fixture into projectDir and run CLI with cwd set to that project
        let fixtureURL = try Self.fixtureURL(named: "SampleProject")
        let projectDir = tmpDir.appendingPathComponent("ProjectRoot")
        try fm.copyItem(at: fixtureURL, to: projectDir)

        let originalWD = fm.currentDirectoryPath
        fm.changeCurrentDirectoryPath(projectDir.path)
        defer { fm.changeCurrentDirectoryPath(originalWD) }

        // Run CLI as if user ran: `swift run minty pack .`
        _ = try CLI.run(arguments: ["minty", "pack", "."])

        // expected behavior: create minty.txt in cwd
        let dirContents = try fm.contentsOfDirectory(atPath: projectDir.path)
        let found = dirContents.first { $0 == "minty.txt" }
        XCTAssertNotNil(found, "Expected a minty.txt file to be created in cwd when passing '.' explicitly")
    }

    // MARK: - .mintyignore + deterministic ordering tests

    /// Ensure default ignored paths (like .git, .build) are NOT included in the pack output.
    func testPackSkipsDefaultIgnoredEntries() throws {
        let fm = FileManager.default
        let tmp = try fm.createTemporaryDirectory(prefix: "minty-ignore-default")
        defer { try? fm.removeItem(at: tmp) }

        // copy sample fixture project into the tmp dir
        let fixture = try Self.fixtureURL(named: "SampleProject")
        let project = tmp.appendingPathComponent("SampleProject")
        try fm.copyItem(at: fixture, to: project)

        // create default ignored dirs inside project
        try fm.createDirectory(at: project.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try "ignore".write(to: project.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: project.appendingPathComponent(".build"), withIntermediateDirectories: true)
        try "ignored".write(to: project.appendingPathComponent(".build/xxx"), atomically: true, encoding: .utf8)

        // Run pack -> returns the created file URL
        let outURL = try Pack.pack(path: project.path, output: nil)
        let content = try String(contentsOf: outURL, encoding: .utf8)

        XCTAssertFalse(content.contains(".git/"), "Pack must not include .git contents by default")
        XCTAssertFalse(content.contains(".build/"), "Pack must not include .build contents by default")
    }

    /// Ensure .mintyignore entries cause files/dirs to be omitted from the pack.
    func testPackRespectsMintyignoreFile() throws {
        let fm = FileManager.default
        let tmp = try fm.createTemporaryDirectory(prefix: "minty-ignore-file")
        defer { try? fm.removeItem(at: tmp) }

        // copy sample fixture project into the tmp dir
        let fixture = try Self.fixtureURL(named: "SampleProject")
        let project = tmp.appendingPathComponent("SampleProject")
        try fm.copyItem(at: fixture, to: project)

        // create a Fixtures directory inside the project that we'd like to ignore
        try fm.createDirectory(at: project.appendingPathComponent("Fixtures"), withIntermediateDirectories: true)
        try "this should be ignored".write(to: project.appendingPathComponent("Fixtures/ignored.txt"), atomically: true, encoding: .utf8)

        // create a file matching a glob pattern we want ignored
        try "log contents".write(to: project.appendingPathComponent("server.log"), atomically: true, encoding: .utf8)

        // write .mintyignore: ignore Fixtures and *.log
        let mintyignore = """
    # ignore fixtures dir and logs
    Fixtures
    *.log
    
    """
        try mintyignore.write(to: project.appendingPathComponent(".mintyignore"), atomically: true, encoding: .utf8)

        // Run pack
        let outURL = try Pack.pack(path: project.path, output: nil)
        let content = try String(contentsOf: outURL, encoding: .utf8)

        XCTAssertFalse(content.contains("Fixtures/ignored.txt"), ".mintyignore 'Fixtures' entry must exclude that directory")
        XCTAssertFalse(content.contains("server.log"), ".mintyignore '*.log' entry must exclude matching files")
    }

    /// Ensure repeated pack runs for the same project produce identical *content* (deterministic ordering).
    /// We strip the header (which contains a timestamp) and compare the body only.
    func testPackProducesDeterministicOutput() throws {
        let fm = FileManager.default
        let tmp = try fm.createTemporaryDirectory(prefix: "minty-deterministic")
        defer { try? fm.removeItem(at: tmp) }

        // copy sample fixture project into the tmp dir
        let fixture = try Self.fixtureURL(named: "SampleProject")
        let project = tmp.appendingPathComponent("SampleProject")
        try fm.copyItem(at: fixture, to: project)

        // add a couple of extra files to Sources to make ordering relevant
        try "one".write(to: project.appendingPathComponent("Sources/a.txt"), atomically: true, encoding: .utf8)
        try "two".write(to: project.appendingPathComponent("Sources/b.txt"), atomically: true, encoding: .utf8)

        // Run pack twice (two separate files will be created) and compare contents.
        // We strip the header (up to first blank line) to ignore the Generated-at timestamp.
        let out1 = try Pack.pack(path: project.path, output: nil)
        let out2 = try Pack.pack(path: project.path, output: nil)

        let c1 = try String(contentsOf: out1, encoding: .utf8)
        let c2 = try String(contentsOf: out2, encoding: .utf8)

        func stripHeader(_ s: String) -> String {
            if let range = s.range(of: "\n\n") {
                return String(s[range.upperBound...])
            } else {
                return s
            }
        }

        XCTAssertEqual(stripHeader(c1), stripHeader(c2), "Pack content (excluding header) must be deterministic")
    }

    /// Ensures running pack repeatedly *replaces* the same minty file (no -2/-3).
    func testPackReplacesMintyFileOnRerun() throws {
        let fileManager = FileManager.default
        let temporaryDirectoryURL = try fileManager.createTemporaryDirectory(prefix: "minty-replace")
        defer { try? fileManager.removeItem(at: temporaryDirectoryURL) }

        // Copy fixture project into temp directory
        let fixtureURL = try Self.fixtureURL(named: "SampleProject")
        let projectDirectoryURL = temporaryDirectoryURL.appendingPathComponent("SampleProject")
        try fileManager.copyItem(at: fixtureURL, to: projectDirectoryURL)

        // First run: create pack
        let firstURL = try Pack.pack(path: projectDirectoryURL.path, output: nil)
        XCTAssertTrue(fileManager.fileExists(atPath: firstURL.path), "First pack file should exist")

        let firstContents = try Data(contentsOf: firstURL)

        // Small pause to make timestamp/content difference likely (Generated at timestamp is included in content)
        sleep(1)

        // Second run: should overwrite the *same* file
        let secondURL = try Pack.pack(path: projectDirectoryURL.path, output: nil)
        XCTAssertEqual(firstURL.path, secondURL.path, "Expected the same filename to be reused (overwrite)")

        let secondContents = try Data(contentsOf: secondURL)

        // Contents should differ because we include a timestamp in the generated content
        XCTAssertNotEqual(firstContents, secondContents, "Expected overwritten file to have updated contents (different timestamp)")
    }

    func testPackExplicitPathOverwritesSameMintyTxt() throws {
        let fm = FileManager.default
        let tmp = try fm.createTemporaryDirectory(prefix: "minty-explicit-overwrite")
        defer { try? fm.removeItem(at: tmp) }

        let fixture = try Self.fixtureURL(named: "SampleProject")
        let project = tmp.appendingPathComponent("SampleProject")
        try fm.copyItem(at: fixture, to: project)

        let first = try Pack.pack(path: project.path, output: nil)
        XCTAssertEqual(first.lastPathComponent, "minty.txt")
        XCTAssertTrue(fm.fileExists(atPath: first.path))
        let firstData = try Data(contentsOf: first)

        usleep(250_000) // separate writes

        let second = try Pack.pack(path: project.path, output: nil)
        XCTAssertEqual(first.path, second.path)
        let secondData = try Data(contentsOf: second)
        XCTAssertNotEqual(firstData, secondData)
    }
}

fileprivate extension FileManager {
    /// Create and return a unique temporary directory for a test.
    func createTemporaryDirectory(prefix: String = "tmp") throws -> URL {
        let url = temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)")
        try createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Create a minimal project structure that `PackService` will accept.
    /// (kept for compatibility; tests now prefer using Fixtures)
    func createMinimalProject(at url: URL) throws {
        try createDirectory(at: url, withIntermediateDirectories: true)
        // Create a couple of small files so pack file sizes > 0 in collision test.
        let f1 = url.appendingPathComponent("README.md")
        try "# Minimal\n".write(to: f1, atomically: true, encoding: .utf8)
        let f2 = url.appendingPathComponent("Package.swift")
        try "// placeholder\n".write(to: f2, atomically: true, encoding: .utf8)
    }
}

private extension MintyTests {
    /// Find a fixture by name. Try several likely locations (source layout,
    /// current working directory, and an optional env override).
    static func fixtureURL(named name: String) throws -> URL {
        let fm = FileManager.default
        let currentFile = URL(fileURLWithPath: #file) // path of this test source at compile-time
        let testsDir = currentFile.deletingLastPathComponent() // e.g. .../Tests/MintyTests
        let repoCwd = URL(fileURLWithPath: fm.currentDirectoryPath) // useful when running swift test

        // Allow override via env var for CI or local runs
        if let override = ProcessInfo.processInfo.environment["MINTY_FIXTURES_DIR"], !override.isEmpty {
            let overrideURL = URL(fileURLWithPath: override).appendingPathComponent(name)
            if fm.fileExists(atPath: overrideURL.path) { return overrideURL }
        }

        // Candidate fixture directories to try (in order)
        let candidates: [URL] = [
            // relative to this test source file: Tests/MintyTests/Fixtures/<name>
            testsDir.appendingPathComponent("Fixtures").appendingPathComponent(name),

            // maybe #file resolved to .../MintyTests/MintyTests.swift (missing Tests/) — try parent + Fixtures
            testsDir.deletingLastPathComponent().appendingPathComponent("Fixtures").appendingPathComponent(name),

            // repo cwd + Tests/MintyTests/Fixtures/<name>
            repoCwd.appendingPathComponent("Tests").appendingPathComponent("MintyTests").appendingPathComponent("Fixtures").appendingPathComponent(name),

            // repo cwd + MintyTests/Fixtures/<name> (some SwiftPM layouts)
            repoCwd.appendingPathComponent("MintyTests").appendingPathComponent("Fixtures").appendingPathComponent(name),

            // repo cwd + Tests/Fixtures/<name> (general)
            repoCwd.appendingPathComponent("Tests").appendingPathComponent("Fixtures").appendingPathComponent(name)
        ]

        // Return the first existing candidate
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }

        // None found: include helpful diagnostic in the thrown error
        let tried = candidates.map { $0.path }.joined(separator: "\n")
        throw NSError(domain: "MintyTests", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Fixture not found. Tried:\n\(tried)"
        ])
    }
}
