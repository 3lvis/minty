// Sources/MintyCore/FailuresService.swift
import Foundation

enum FailuresError: Error {
    case notFound(String)
}

struct Failures {
    static func parseLog(at path: String) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { throw FailuresError.notFound(path) }

        // placeholder: read file and extract lines that look like test failures
        let content = try String(contentsOfFile: path)
        let failures = content
            .split(separator: "\n")
            .filter { $0.lowercased().contains("error") || $0.lowercased().contains("failed") }
            .joined(separator: "\n")

        let outName = "minty-failures-\(URL(fileURLWithPath: path).lastPathComponent)"
        FileHandle.standardOutput.write(Data(("Failures from: \(path)\n\n" + failures).utf8))
        print("\n(placeholder) wrote failures report: \(outName)")
    }

    static func parseLatest() throws {
        // placeholder: simple heuristic - find newest .log or .xcresult in cwd
        let fm = FileManager.default
        let cwd = fm.currentDirectoryPath
        let items = try fm.contentsOfDirectory(atPath: cwd)
        let candidates = items.filter { $0.hasSuffix(".log") || $0.hasSuffix(".xcresult") }
        guard let latest = candidates.sorted().last else { throw FailuresError.notFound("No logs or .xcresult found in \(cwd)") }
        try parseLog(at: latest)
    }
}
