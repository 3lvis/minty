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
    /// - If `output` is provided it must be a directory path where the file will be written.
    /// - If `output` is nil the file is written to:
    ///    - the process current working directory if `path` resolves to the cwd or is "."
    ///    - otherwise, the parent directory of the project directory (so tests that pass an explicit
    ///      project path will find the generated file next to the project folder).
    /// The returned URL is the path of the written file.
    public static func pack(path: String, output: String?) throws -> URL {
        let fm = FileManager.default

        // Resolve input path into an absolute, standardized URL
        let sourceURL = URL(fileURLWithPath: path)
        let resolvedSource = sourceURL.resolvingSymlinksInPath().standardizedFileURL

        // If the caller passed a non-dot path and it doesn't exist, fail early
        if path != "." && !fm.fileExists(atPath: resolvedSource.path) {
            throw PackError.sourceNotFound(resolvedSource.path)
        }

        // Canonicalize CWD
        let cwdURL = URL(fileURLWithPath: fm.currentDirectoryPath).resolvingSymlinksInPath().standardizedFileURL

        // Decide whether the provided path refers to the current directory
        let isCwd = (path == ".") || (resolvedSource.path == cwdURL.path)

        // Determine projectDir (the directory we should walk)
        let projectDir: URL = {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: resolvedSource.path, isDirectory: &isDir) {
                return isDir.boolValue ? resolvedSource : resolvedSource.deletingLastPathComponent()
            } else {
                // fallback, shouldn't usually happen because we checked earlier
                return resolvedSource.deletingLastPathComponent()
            }
        }()

        // Determine where to write the output
        let writeDir: URL
        if let out = output, !out.isEmpty {
            writeDir = URL(fileURLWithPath: out, isDirectory: true)
        } else {
            writeDir = isCwd ? cwdURL : projectDir.deletingLastPathComponent()
        }

        // Filename base
        let projectNameCandidate = resolvedSource.lastPathComponent
        let filenameBase = isCwd ? "minty" : "minty-\(projectNameCandidate)"

        // Ensure write dir exists
        try fm.createDirectory(at: writeDir, withIntermediateDirectories: true)

        // Pick a non-colliding filename
        var candidate = writeDir.appendingPathComponent("\(filenameBase).txt")
        var suffix = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = writeDir.appendingPathComponent("\(filenameBase)-\(suffix).txt")
            suffix += 1
        }

        // Prepare enumeration
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .nameKey]
        let enumerator = fm.enumerator(at: projectDir, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants, .skipsHiddenFiles], errorHandler: { (url, err) -> Bool in
            // don't stop on errors
            return true
        })

        var parts: [String] = []

        // Skip certain directory/file names entirely
        let skipDirNames: Set<String> = [".git", ".build", "node_modules"]
        func shouldSkip(_ url: URL) -> Bool {
            if url.path.hasSuffix(".xcresult") { return true }
            if url.lastPathComponent.hasPrefix("minty") && url.path.hasSuffix(".txt") { return true } // avoid recursion
            if skipDirNames.contains(url.lastPathComponent) { return true }
            return false
        }

        while let item = enumerator?.nextObject() as? URL {
            // If the item or its ancestor matches a skip, skip descendants
            if shouldSkip(item) {
                enumerator?.skipDescendants()
                continue
            }

            // Only regular files
            let rv = try? item.resourceValues(forKeys: Set(keys))
            if rv?.isDirectory == true { continue }

            // Compute relative path against projectDir
            var relPath = item.path
            if relPath.hasPrefix(projectDir.path + "/") {
                relPath = String(relPath.dropFirst(projectDir.path.count + 1))
            } else if relPath == projectDir.path {
                relPath = item.lastPathComponent
            }

            // Read file data
            let data: Data
            do {
                data = try Data(contentsOf: item)
            } catch {
                // if we can't read a file, add a marker but continue
                parts.append("----- FILE: \(relPath) -----\n")
                parts.append("(could not read file: \(error))\n\n")
                continue
            }

            if let text = String(data: data, encoding: .utf8) {
                parts.append("----- FILE: \(relPath) -----\n")
                parts.append(text)
                if !text.hasSuffix("\n") { parts.append("\n") }
                parts.append("\n")
            } else {
                // Binary file: base64 encode
                parts.append("----- FILE (binary): \(relPath) -----\n")
                parts.append("(binary, \(data.count) bytes — base64 below)\n")
                let b64 = data.base64EncodedString()
                // chunk base64 for readability
                let chunk = 76
                var idx = b64.startIndex
                while idx < b64.endIndex {
                    let end = b64.index(idx, offsetBy: chunk, limitedBy: b64.endIndex) ?? b64.endIndex
                    parts.append(String(b64[idx..<end]))
                    parts.append("\n")
                    idx = end
                }
                parts.append("\n")
            }
        }

        // Header
        let header = """
        Pack generated for project: \(projectNameCandidate.isEmpty ? "project" : projectNameCandidate)
        Source path: \(path)
        Generated at: \(ISO8601DateFormatter().string(from: Date()))
        
        """

        let final = header + parts.joined()

        // Write final content
        do {
            try final.write(to: candidate, atomically: true, encoding: .utf8)
        } catch {
            throw PackError.cannotWrite("Failed to write pack to \(candidate.path): \(error)")
        }

        return candidate
    }
}
