// Sources/MintyCore/Pack.swift
import Foundation

public enum PackError: Error, CustomStringConvertible {
    case cannotWrite(String)
    case sourceNotFound(String)

    public var description: String {
        switch self {
        case .cannotWrite(let s): return "Cannot write: \(s)"
        case .sourceNotFound(let s): return "Source not found: \(s)"
        }
    }
}

public struct Pack {
    /// Create a concatenated "pack" file for the project at `path`.
    /// Writes a human-readable .txt that contains each file preceded by a header:
    /// ----- FILE: <relative/path> -----
    /// <file contents or base64 if binary>
    public static func pack(path: String, output: String?) throws -> URL {
        let fm = FileManager.default

        // Resolve and validate source
        let sourceURL = URL(fileURLWithPath: path)
        let resolvedSource = sourceURL.resolvingSymlinksInPath().standardizedFileURL
        if path != "." && !fm.fileExists(atPath: resolvedSource.path) {
            throw PackError.sourceNotFound(resolvedSource.path)
        }

        // canonical cwd
        let cwdURL = URL(fileURLWithPath: fm.currentDirectoryPath).resolvingSymlinksInPath().standardizedFileURL

        // Determine whether the source refers to cwd
        let isCwd: Bool = (path == ".") || (resolvedSource.path == cwdURL.path)

        // Determine project root directory to enumerate
        let projectRoot: URL = {
            if fm.fileExists(atPath: resolvedSource.path, isDirectory: nil) {
                var isDir: ObjCBool = false
                fm.fileExists(atPath: resolvedSource.path, isDirectory: &isDir)
                return isDir.boolValue ? resolvedSource : resolvedSource.deletingLastPathComponent()
            } else {
                return resolvedSource.deletingLastPathComponent()
            }
        }()

        // Where to write output
        let writeDir: URL
        if let out = output, !out.isEmpty {
            writeDir = URL(fileURLWithPath: out, isDirectory: true)
        } else {
            writeDir = isCwd ? cwdURL : projectRoot
        }

        // Filename base
        let projectNameCandidate = resolvedSource.lastPathComponent
        let filenameBase = isCwd ? "minty" : "minty-\(projectNameCandidate)"

        // Ensure write dir exists
        try fm.createDirectory(at: writeDir, withIntermediateDirectories: true)

        // Pick non-colliding candidate
        var candidateURL = writeDir.appendingPathComponent("\(filenameBase).txt")
        var suffix = 2
        while fm.fileExists(atPath: candidateURL.path) {
            candidateURL = writeDir.appendingPathComponent("\(filenameBase)-\(suffix).txt")
            suffix += 1
        }

        // Enumerate files and build content
        var outputParts: [String] = []
        let skipNames: Set<String> = [".git", ".build", "node_modules", ".DS_Store"]
        let skipSuffixes: [String] = ["*.xcresult"] // not used directly, but we do name checks

        // Use enumerator (skips hidden by options)
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .nameKey]
        let enumerator = fm.enumerator(at: projectRoot, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants, .skipsHiddenFiles], errorHandler: { (url, err) -> Bool in
            // continue on errors
            return true
        })

        while let item = enumerator?.nextObject() as? URL {
            // Skip the output file(s) if they are inside the project root
            if candidateURL.deletingLastPathComponent().path == item.deletingLastPathComponent().path {
                // If the file name starts with "minty", skip it to avoid recursion
                if item.lastPathComponent.hasPrefix("minty") && item.path.hasSuffix(".txt") {
                    continue
                }
            }

            // Skip by name
            if skipNames.contains(item.lastPathComponent) {
                enumerator?.skipDescendants()
                continue
            }

            // Skip .xcresult directories and similar
            if item.path.hasSuffix(".xcresult") {
                enumerator?.skipDescendants()
                continue
            }

            // Only handle regular files
            let res = try? item.resourceValues(forKeys: Set(keys))
            if res?.isDirectory == true { continue }

            // Compute a path relative to projectRoot
            let relPath = item.path.replacingOccurrences(of: projectRoot.path + "/", with: "")

            // Read data
            let data = try Data(contentsOf: item)

            // Try to interpret as UTF-8 text
            if let text = String(data: data, encoding: .utf8) {
                outputParts.append("----- FILE: \(relPath) -----\n")
                outputParts.append(text)
                outputParts.append("\n\n")
            } else {
                // Binary: write a marker and base64 so it's still a faithful pack
                let b64 = data.base64EncodedString()
                outputParts.append("----- FILE (binary): \(relPath) -----\n")
                outputParts.append("(binary, \(data.count) bytes — base64 below)\n")
                // To avoid giant single-line base64 in some UIs, chunk it (optional)
                let chunkSize = 76
                var idx = b64.startIndex
                while idx < b64.endIndex {
                    let end = b64.index(idx, offsetBy: chunkSize, limitedBy: b64.endIndex) ?? b64.endIndex
                    outputParts.append(String(b64[idx..<end]))
                    outputParts.append("\n")
                    idx = end
                }
                outputParts.append("\n\n")
            }
        }

        // Prepend a header with basic metadata
        let header = """
        Pack generated for project: \(projectNameCandidate.isEmpty ? "project" : projectNameCandidate)
        Source path: \(path)
        Generated at: \(ISO8601DateFormatter().string(from: Date()))
        
        """

        let finalContent = header + outputParts.joined()

        // Write final file
        do {
            try finalContent.write(to: candidateURL, atomically: true, encoding: .utf8)
        } catch {
            throw PackError.cannotWrite("Failed to write pack to \(candidateURL.path): \(error)")
        }

        return candidateURL
    }
}
