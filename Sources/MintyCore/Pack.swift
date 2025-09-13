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

fileprivate struct IgnoreMatcher {
    let exact: Set<String>
    let regexes: [NSRegularExpression]

    init(fromLines lines: [String]) {
        var exactSet = Set<String>()
        var regs: [NSRegularExpression] = []
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") { continue }
            if line.contains("*") {
                // convert simple glob to regex: '*' => '.*'
                let escaped = NSRegularExpression.escapedPattern(for: line)
                let pattern = "^" + escaped.replacingOccurrences(of: "\\*", with: ".*") + "$"
                if let re = try? NSRegularExpression(pattern: pattern, options: []) {
                    regs.append(re)
                }
            } else {
                exactSet.insert(line)
            }
        }
        self.exact = exactSet
        self.regexes = regs
    }

    func matches(_ relativePath: String, topLevelName: String) -> Bool {
        // check exact names: either exact match on the top-level component or the entire rel path
        if exact.contains(relativePath) || exact.contains(topLevelName) {
            return true
        }
        // check globs
        for re in regexes {
            let range = NSRange(relativePath.startIndex..<relativePath.endIndex, in: relativePath)
            if re.firstMatch(in: relativePath, options: [], range: range) != nil {
                return true
            }
            // also test topLevelName against globs
            let tRange = NSRange(topLevelName.startIndex..<topLevelName.endIndex, in: topLevelName)
            if re.firstMatch(in: topLevelName, options: [], range: tRange) != nil {
                return true
            }
        }
        return false
    }
}

public struct Pack {
    @discardableResult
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
        let isCwd = (path == ".") || (resolvedSource.path == cwdURL.path)

        // Determine projectDir (the directory we should walk)
        let projectDir: URL = {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: resolvedSource.path, isDirectory: &isDir) {
                return isDir.boolValue ? resolvedSource : resolvedSource.deletingLastPathComponent()
            } else {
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

        // **Overwrite behavior**: write to the base filename, replacing any previous file.
        let candidate = writeDir.appendingPathComponent("\(filenameBase).txt")

        // (The rest of your enumeration / collecting / ignore / deterministic sorting code stays exactly as before.)
        // Default ignore lines (we always ignore these names)
        let defaultIgnores = [
            ".git",
            ".build",
            "node_modules",
            ".DS_Store",
            ".xcresult"
        ]

        // Load .mintyignore from project root (if present) and merge with defaults
        let mintyignoreURL = projectDir.appendingPathComponent(".mintyignore")
        var ignoreLines = defaultIgnores
        if fm.fileExists(atPath: mintyignoreURL.path) {
            if let txt = try? String(contentsOf: mintyignoreURL, encoding: .utf8) {
                let lines = txt.components(separatedBy: .newlines)
                ignoreLines.append(contentsOf: lines)
            }
        }
        let matcher = IgnoreMatcher(fromLines: ignoreLines)

        // Enumerate files and build a list of included file URLs
        var includedFiles: [URL] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
        let enumerator = fm.enumerator(at: projectDir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles], errorHandler: { (url, err) -> Bool in
            return true
        })

        while let u = enumerator?.nextObject() as? URL {
            guard let rv = try? u.resourceValues(forKeys: Set(keys)) else { continue }
            if rv.isDirectory == true { continue }

            // compute rel path and top-level name
            guard var rel = u.path.removingPrefix(projectDir.path + "/") else {
                continue
            }
            if rel.hasPrefix("/") { rel.removeFirst() } // safe-guard
            let components = rel.split(separator: "/")
            guard components.count > 0 else { continue }
            let top = String(components[0])

            // skip generated pack files inside project (avoid recursion)
            if u.lastPathComponent.hasPrefix("minty") && u.path.hasSuffix(".txt") { continue }

            // Apply ignore matcher
            if matcher.matches(rel, topLevelName: top) { continue }

            includedFiles.append(u)
        }

        // Deterministic ordering
        includedFiles.sort { $0.path < $1.path }

        // Build content
        var parts: [String] = []
        for fileURL in includedFiles {
            var rel = fileURL.path
            if rel.hasPrefix(projectDir.path + "/") {
                rel = String(rel.dropFirst(projectDir.path.count + 1))
            }
            let data: Data
            do {
                data = try Data(contentsOf: fileURL)
            } catch {
                parts.append("----- FILE: \(rel) -----\n")
                parts.append("(could not read file: \(error))\n\n")
                continue
            }

            if let text = String(data: data, encoding: .utf8) {
                parts.append("----- FILE: \(rel) -----\n")
                parts.append(text)
                if !text.hasSuffix("\n") { parts.append("\n") }
                parts.append("\n")
            } else {
                parts.append("----- FILE (binary): \(rel) -----\n")
                parts.append("(binary, \(data.count) bytes — base64 below)\n")
                let b64 = data.base64EncodedString()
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

        let header = """
    Pack generated for project: \(projectNameCandidate.isEmpty ? "project" : projectNameCandidate)
    Source path: \(path)
    Generated at: \(ISO8601DateFormatter().string(from: Date()))
    
    """

        let final = header + parts.joined()

        // Write final content (overwrites candidate file if it exists)
        do {
            try final.write(to: candidate, atomically: true, encoding: .utf8)
        } catch {
            throw PackError.cannotWrite("Failed to write pack to \(candidate.path): \(error)")
        }

        return candidate
    }
}

// small helper to remove prefix safely
fileprivate extension String {
    func removingPrefix(_ prefix: String) -> String? {
        guard self.hasPrefix(prefix) else { return nil }
        return String(self.dropFirst(prefix.count))
    }
}
