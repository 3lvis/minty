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

        let projectDirectoryURL = temporaryDirectoryURL.appendingPathComponent("MyProject")
        try fileManager.createMinimalProject(at: projectDirectoryURL)

        let originalWorkingDirectory = fileManager.currentDirectoryPath
        fileManager.changeCurrentDirectoryPath(temporaryDirectoryURL.path)
        defer { fileManager.changeCurrentDirectoryPath(originalWorkingDirectory) }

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
    // New tests that assert the intended CLI behaviours (pack with no path,
    // pack with explicit path -> minty-<basename>.txt and failures variants).
    // These codify the behaviour you'll implement next.
    // ---------------------------------------------------------------------

    func testCLIpackDefaultCreatesMintyTxtInCwd() throws {
        let fm = FileManager.default
        let tmpDir = try fm.createTemporaryDirectory(prefix: "minty-cli-default")
        defer { try? fm.removeItem(at: tmpDir) }

        // make the project in the dir and run pack with no path (cwd is project)
        let projectDir = tmpDir.appendingPathComponent("ProjectRoot")
        try fm.createMinimalProject(at: projectDir)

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

        let projectDir = tmpDir.appendingPathComponent("MyApp")
        try fm.createMinimalProject(at: projectDir)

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
}

fileprivate extension FileManager {
    /// Create and return a unique temporary directory for a test.
    func createTemporaryDirectory(prefix: String = "tmp") throws -> URL {
        let url = temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)")
        try createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Create a minimal project structure that `PackService` will accept.
    func createMinimalProject(at url: URL) throws {
        try createDirectory(at: url, withIntermediateDirectories: true)
        // Create a couple of small files so pack file sizes > 0 in collision test.
        let f1 = url.appendingPathComponent("README.md")
        try "# Minimal\n".write(to: f1, atomically: true, encoding: .utf8)
        let f2 = url.appendingPathComponent("Package.swift")
        try "// placeholder\n".write(to: f2, atomically: true, encoding: .utf8)
    }
}
