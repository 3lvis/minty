import XCTest
@testable import MintyCore

#if os(Linux)
import Glibc
#else
import Darwin
#endif

final class MintyTests: XCTestCase {
    func testCLIpackInProcess() throws {
        let fm = FileManager.default
        let tmpDir = try fm.createTemporaryDirectory(prefix: "minty-cli-test")
        defer { try? fm.removeItem(at: tmpDir) }

        let projectDir = tmpDir.appendingPathComponent("MyProject")
        try fm.createMinimalProject(at: projectDir)

        let out = try CLI.run(arguments: ["minty", "pack", projectDir.path, "--output", "-"])
        XCTAssertTrue(out.lowercased().contains("minty pack"))
        XCTAssertTrue(out.contains(projectDir.path))
    }

    /// Packs a minimal project and asserts the service writes a readable line to stdout
    func testPackWritesToStdout() throws {
        let fileManager = FileManager.default
        let temporaryDirectoryURL = try fileManager.createTemporaryDirectory(prefix: "minty-test")
        defer { try? fileManager.removeItem(at: temporaryDirectoryURL) }

        let projectDirectoryURL = temporaryDirectoryURL.appendingPathComponent("MyProject")
        try fileManager.createMinimalProject(at: projectDirectoryURL)

        let capturedOutput = try captureStandardOutput {
            try Pack.pack(path: projectDirectoryURL.path, output: "-")
        }

        XCTAssertTrue(capturedOutput.lowercased().contains("minty pack"))
        XCTAssertTrue(capturedOutput.contains(projectDirectoryURL.path))
    }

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
    }
}

fileprivate extension XCTestCase {
    /// Capture stdout while executing `body`. Keeps the implementation compact and test-local.
    func captureStandardOutput(_ body: () throws -> Void) throws -> String {
        let originalStdoutDescriptor = dup(STDOUT_FILENO)

        var fileDescriptors: [Int32] = [0, 0]
        precondition(pipe(&fileDescriptors) == 0, "pipe() failed")
        let readFileDescriptor = fileDescriptors[0]
        let writeFileDescriptor = fileDescriptors[1]

        fflush(stdout); fflush(stderr)
        precondition(dup2(writeFileDescriptor, STDOUT_FILENO) != -1, "dup2 failed")
        close(writeFileDescriptor)

        var capturedError: Error?
        do { try body() } catch { capturedError = error }

        fflush(stdout)
        precondition(dup2(originalStdoutDescriptor, STDOUT_FILENO) != -1, "dup2 restore failed")
        close(originalStdoutDescriptor)

        let fileHandle = FileHandle(fileDescriptor: readFileDescriptor)
        let capturedData = fileHandle.readDataToEndOfFile()
        fileHandle.closeFile()

        if let error = capturedError { throw error }
        return String(data: capturedData, encoding: .utf8) ?? ""
    }
}
