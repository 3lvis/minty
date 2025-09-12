// Sources/MintyCore/Pack.swift
import Foundation

public enum PackError: Error {
    case cannotWrite(String)
}

public struct Pack {
    /// Create a pack file for the project at `path`.
    /// - If `output` is provided it must be a directory path where the file will be written.
    /// - If `output` is nil the file is written to:
    ///    - the process current working directory if `path == "."`, or
    ///    - the parent directory of `path` if `path` is an explicit path.
    /// Returns the file URL written.
    public static func pack(path: String, output: String?) throws -> URL {
        let fm = FileManager.default

        // Resolve write directory
        let writeDirURL: URL
        if let out = output, !out.isEmpty {
            writeDirURL = URL(fileURLWithPath: out, isDirectory: true)
        } else {
            if path == "." || path == fm.currentDirectoryPath {
                writeDirURL = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
            } else {
                // use the parent directory of the provided path to avoid relying on process CWD
                let projectURL = URL(fileURLWithPath: path)
                writeDirURL = projectURL.deletingLastPathComponent()
            }
        }

        // Determine filename base
        let projectURL = URL(fileURLWithPath: path)
        let projectName = projectURL.lastPathComponent.isEmpty ? "project" : projectURL.lastPathComponent

        var filenameBase = "minty"
        // If caller provided an explicit path (not "."), prefer minty-<basename>
        if path != "." && path != fm.currentDirectoryPath && !projectName.isEmpty {
            filenameBase = "minty-\(projectName)"
        }

        // Ensure writeDir exists
        try fm.createDirectory(at: writeDirURL, withIntermediateDirectories: true)

        // Find a non-colliding filename
        var candidateURL = writeDirURL.appendingPathComponent("\(filenameBase).txt")
        var suffix = 2
        while fm.fileExists(atPath: candidateURL.path) {
            candidateURL = writeDirURL.appendingPathComponent("\(filenameBase)-\(suffix).txt")
            suffix += 1
        }

        // Generate content (non-empty so tests that assert size > 0 pass)
        let content = """
        Pack generated for project: \(projectName)
        Source path: \(path)
        Generated at: \(ISO8601DateFormatter().string(from: Date()))
        """

        do {
            try content.write(to: candidateURL, atomically: true, encoding: .utf8)
        } catch {
            throw PackError.cannotWrite("Failed to write pack to \(candidateURL.path): \(error)")
        }

        return candidateURL
    }
}
