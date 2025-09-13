import XCTest
@testable import MintyCore

#if os(Linux)
import Glibc
#else
import Darwin
#endif

final class MintyTests: XCTestCase {
    /// Ensures repeated packs create files with a `minty` prefix and produce new files on re-run.
    func testPackCreatesMintyFileAndHandlesCollisions() throws {
        let fileManager = FileManager.default
        let temporaryDirectoryURL = try fileManager.createTemporaryDirectory(prefix: "minty-test")
        defer { try? fileManager.removeItem(at: temporaryDirectoryURL) }

        // Copy fixture project into temp directory so Pack.pack has a realistic project
        let fixtureURL = try Self.fixtureURL(named: "SampleProject")
        let projectDirectoryURL = temporaryDirectoryURL.appendingPathComponent("SampleProject")
        try fileManager.copyItem(at: fixtureURL, to: projectDirectoryURL)

        // Run pack against copied fixture
        try Pack.pack(path: projectDirectoryURL.path, output: nil)

        var directoryContents = try fileManager.contentsOfDirectory(atPath: temporaryDirectoryURL.path)
        directoryContents.sort()
        let firstMintyFiles = directoryContents.filter { $0.hasPrefix("minty") }
        XCTAssertFalse(firstMintyFiles.isEmpty)

        let beforeSet = Set(firstMintyFiles)

        try Pack.pack(path: projectDirectoryURL.path, output: nil)

        directoryContents = try fileManager.contentsOfDirectory(atPath: temporaryDirectoryURL.path)
        directoryContents.sort()
        let secondMintyFiles = directoryContents.filter { $0.hasPrefix("minty") }
        XCTAssertGreaterThanOrEqual(secondMintyFiles.count, firstMintyFiles.count + 1)

        let afterSet = Set(secondMintyFiles)
        XCTAssertFalse(afterSet.subtracting(beforeSet).isEmpty)

        for filename in secondMintyFiles.sorted() {
            let fileURL = temporaryDirectoryURL.appendingPathComponent(filename)
            let fileAttributes = try fileManager.attributesOfItem(atPath: fileURL.path)
            if let sizeNumber = fileAttributes[.size] as? NSNumber {
                XCTAssertGreaterThan(sizeNumber.intValue, 0)
            }
        }
    }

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

        // expected behavior: create minty.txt (or minty-1.txt etc.)
        let dirContents = try fm.contentsOfDirectory(atPath: projectDir.path)
        let mintyFiles = dirContents.filter { $0.hasPrefix("minty") && $0.hasSuffix(".txt") }
        XCTAssertFalse(mintyFiles.isEmpty, "Expected a minty*.txt file to be created in cwd")
    }

    func testCLIpackExplicitPathCreatesMintyBasename() throws {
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

        // intended behavior: minty-MyApp.txt (or with suffixes on collision)
        let dirContents = try fm.contentsOfDirectory(atPath: tmpDir.path)
        let expectedPrefix = "minty-MyApp"
        let found = dirContents.first { $0.hasPrefix(expectedPrefix) && $0.hasSuffix(".txt") }
        XCTAssertNotNil(found, "Expected a file named starting with \(expectedPrefix).txt to be created")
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
        XCTAssertTrue(out.lowercased().contains("failures from") || out.lowercased().contains("wrote failures report"))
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
        XCTAssertTrue(out.lowercased().contains("failures from") || out.lowercased().contains("wrote failures report"))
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

        // expected behavior: create minty.txt (or minty-1.txt etc.) in cwd
        let dirContents = try fm.contentsOfDirectory(atPath: projectDir.path)
        let mintyFiles = dirContents.filter { $0.hasPrefix("minty") && $0.hasSuffix(".txt") }
        XCTAssertFalse(mintyFiles.isEmpty, "Expected a minty*.txt file to be created in cwd when passing '.' explicitly")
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

        // Run pack twice (two separate files will be created) and compare contents
        let out1 = try Pack.pack(path: project.path, output: nil)
        let out2 = try Pack.pack(path: project.path, output: nil)

        let c1 = try String(contentsOf: out1, encoding: .utf8)
        let c2 = try String(contentsOf: out2, encoding: .utf8)

        XCTAssertEqual(c1, c2, "Pack output must be deterministic: two runs should produce identical contents")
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
