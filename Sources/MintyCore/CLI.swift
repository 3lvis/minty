// Sources/MintyCore/CLI.swift
import Foundation

public enum CLIError: Error, CustomStringConvertible {
    case invalidUsage(String)
    case packFailed(String)
    case failuresFailed(String)

    public var description: String {
        switch self {
        case .invalidUsage(let s): return "Invalid usage: \(s)"
        case .packFailed(let s): return "Pack failed: \(s)"
        case .failuresFailed(let s): return "Failures parse failed: \(s)"
        }
    }
}

public struct CLI {
    /// Run CLI with argv-style arguments (first item usually the program name).
    /// Returns captured stdout text produced by the invoked command.
    public static func run(arguments: [String]) throws -> String {
        var args = arguments
        if !args.isEmpty { args.removeFirst() } // drop program name

        guard let sub = args.first else {
            throw CLIError.invalidUsage("No subcommand provided. Use 'pack' or 'failures'.")
        }

        switch sub {
        case "pack":
            var path: String? = nil
            var output: String? = nil

            var i = 1
            while i < args.count {
                let a = args[i]
                if a == "-o" || a == "--output" {
                    i += 1
                    if i < args.count { output = args[i] }
                } else if a.hasPrefix("-") {
                    throw CLIError.invalidUsage("Unknown option '\(a)' for 'pack'")
                } else {
                    if path == nil { path = a }
                }
                i += 1
            }

            let resolvedPath = path ?? FileManager.default.currentDirectoryPath
            return try captureStandardOutput {
                do {
                    try Pack.pack(path: resolvedPath, output: output)
                } catch {
                    throw CLIError.packFailed(String(describing: error))
                }
            }

        case "failures":
            var log: String? = nil
            var latest = false

            var i = 1
            while i < args.count {
                let a = args[i]
                if a == "-l" || a == "--log" {
                    i += 1
                    if i < args.count { log = args[i] }
                } else if a == "--latest" {
                    latest = true
                } else if a.hasPrefix("-") {
                    throw CLIError.invalidUsage("Unknown option '\(a)' for 'failures'")
                }
                i += 1
            }

            return try captureStandardOutput {
                do {
                    if latest {
                        try Failures.parseLatest()
                    } else if let l = log {
                        try Failures.parseLog(at: l)
                    } else {
                        throw CLIError.invalidUsage("Either --latest or -l <log> must be provided for 'failures'")
                    }
                } catch {
                    throw CLIError.failuresFailed(String(describing: error))
                }
            }

        default:
            throw CLIError.invalidUsage("Unknown subcommand '\(sub)'. Use 'pack' or 'failures'.")
        }
    }
}

/// Helper: capture stdout while executing body and return captured text.
fileprivate func captureStandardOutput<T>(_ body: () throws -> T) throws -> String {
    let originalStdout = dup(STDOUT_FILENO)

    var fds: [Int32] = [0, 0]
    precondition(pipe(&fds) == 0, "pipe() failed")
    let readFD = fds[0]
    let writeFD = fds[1]

    fflush(stdout); fflush(stderr)
    precondition(dup2(writeFD, STDOUT_FILENO) != -1, "dup2 failed")
    close(writeFD)

    var capturedErr: Error?
    do {
        _ = try body()
    } catch {
        capturedErr = error
    }

    fflush(stdout)
    precondition(dup2(originalStdout, STDOUT_FILENO) != -1, "dup2 restore failed")
    close(originalStdout)

    let fh = FileHandle(fileDescriptor: readFD)
    let data = fh.readDataToEndOfFile()
    fh.closeFile()

    if let err = capturedErr { throw err }
    return String(data: data, encoding: .utf8) ?? ""
}
