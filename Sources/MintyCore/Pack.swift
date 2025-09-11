// Sources/MintyCore/PackService.swift
import Foundation

enum PackError: Error {
    case cannotReadDirectory(String)
    case cannotWriteOutput(String)
}

struct Pack {
    /// Minimal placeholder pack implementation.
    /// - If output == "-" -> writes to stdout.
    /// - If output is nil -> writes to `minty.txt` (adds `-1`, `-2` suffixes on collision).
    static func pack(path: String, output: String?) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else {
            throw PackError.cannotReadDirectory("Path not found: \(path)")
        }

        // This is where real packing logic goes: traverse files, select extensions, zip or concatenate.
        let blob = "-- MINTY PACK for: \(path) --\n(placeholder)\n"

        if let out = output, out == "-" {
            // write to stdout
            FileHandle.standardOutput.write(Data(blob.utf8))
            return
        }

        // choose filename
        let baseName = "minty"
        var target = "minty.txt"
        var counter = 1
        while fm.fileExists(atPath: target) {
            counter += 1
            target = "\(baseName)-\(counter).txt"
        }

        do {
            try blob.write(toFile: target, atomically: true, encoding: .utf8)
            print("Wrote pack to: \(target)")
        } catch {
            throw PackError.cannotWriteOutput(error.localizedDescription)
        }
    }
}
