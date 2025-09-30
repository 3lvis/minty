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

/// Thin CLI wrapper around the Minty core library used by tests.
///
/// - The `run(arguments:)` function captures stdout and returns it as a `String`
///   so tests can assert on CLI output without shelling out to an external process.
public enum CLI {
    /// Capture stdout while executing `body`. This function may throw if `body` throws.
    private static func captureStandardOutput<T>(_ body: () throws -> T) throws -> (T, String) {
        // Save original stdout FD
        let originalStdout = dup(STDOUT_FILENO)
        precondition(originalStdout != -1, "dup failed")

        // Create pipe
        var fds: [Int32] = [0, 0]
        precondition(pipe(&fds) == 0, "pipe failed")
        let readFD = fds[0]
        let writeFD = fds[1]

        // Redirect stdout -> writeFD
        fflush(stdout)
        precondition(dup2(writeFD, STDOUT_FILENO) != -1, "dup2 failed")
        close(writeFD)

        var result: T!
        var capturedError: Error?
        do {
            result = try body()
        } catch {
            capturedError = error
        }

        // restore stdout
        fflush(stdout)
        precondition(dup2(originalStdout, STDOUT_FILENO) != -1, "dup2 restore failed")
        close(originalStdout)

        // read from pipe
        let fh = FileHandle(fileDescriptor: readFD)
        let data = fh.readDataToEndOfFile()
        fh.closeFile()

        // Propagate the captured error if any
        if let err = capturedError {
            throw err
        }

        let out = String(data: data, encoding: .utf8) ?? ""
        return (result, out)
    }

    /// Run the CLI with the provided arguments and return what it wrote to stdout.
    ///
    /// Expected argument forms (tests use these):
    /// - ["minty", "pack"]                     -> pack cwd (minty.txt)
    /// - ["minty", "pack", "<path>"]           -> pack explicit path
    /// - ["minty", "failures", "-l", "<log>"]  -> parse log file
    /// - ["minty", "failures", "--latest"]     -> auto-discover latest log
    public static func run(arguments: [String]) throws -> String {
        // capture stdout from the invoked operations and return it
        let (_, captured) = try captureStandardOutput {
            try runInternal(arguments: arguments)
        }
        return captured
    }

    private static func runInternal(arguments: [String]) throws {
        guard arguments.count >= 2 else {
            throw CLIError.invalidUsage("no command provided")
        }

        // first argument is executable name; the second is command
        let command = arguments[1]

        switch command {
        case "pack":
            // pack [<path>] or pack
            let pathArg: String
            if arguments.count >= 3 {
                pathArg = arguments[2]
            } else {
                // default: pack current working directory
                pathArg = "."
            }

            do {
                let fm = FileManager.default

                if pathArg != "." {
                    // When an explicit path is provided, write the pack into the current
                    // working directory (CWD) but use the requested project path as the source.
                    let cwd = fm.currentDirectoryPath
                    let outURL = try Pack.pack(path: pathArg, output: cwd)
                    print("Wrote pack to: \(outURL.lastPathComponent)")
                } else {
                    // Packing the current directory -> write in-place (project dir)
                    let outURL = try Pack.pack(path: pathArg, output: nil)
                    print("Wrote pack to: \(outURL.lastPathComponent)")
                }
            } catch {
                throw CLIError.packFailed("\(error)")
            }

        case "failures":
            // flags: -l <log>   or   --latest   or   "-" for stdin
            if arguments.count >= 3 {
                let flag = arguments[2]
                if flag == "-l" || flag == "--log" {
                    guard arguments.count >= 4 else { throw CLIError.invalidUsage("missing log path for -l") }
                    let logPath = arguments[3]
                    do {
                        try Failures.parseLog(at: logPath)
                    } catch {
                        throw CLIError.failuresFailed("\(error)")
                    }
                } else if flag == "--latest" {
                    do {
                        try Failures.parseLatest()
                    } catch {
                        throw CLIError.failuresFailed("\(error)")
                    }
                } else if flag == "-" {
                    // Read stdin (support basic piping: read all stdin and parse)
                    let stdinData = FileHandle.standardInput.readDataToEndOfFile()
                    if let s = String(data: stdinData, encoding: .utf8) {
                        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("minty-stdin-\(UUID().uuidString).log")
                        try s.write(to: temp, atomically: true, encoding: .utf8)
                        do {
                            try Failures.parseLog(at: temp.path)
                        } catch {
                            throw CLIError.failuresFailed("\(error)")
                        }
                    } else {
                        throw CLIError.invalidUsage("unable to read stdin")
                    }
                } else {
                    throw CLIError.invalidUsage("unknown failures flag: \(flag)")
                }
            } else {
                throw CLIError.invalidUsage("missing arguments for failures")
            }

        default:
            throw CLIError.invalidUsage("unknown command: \(command)")
        }
    }
}
