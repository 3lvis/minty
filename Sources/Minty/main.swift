// Sources/Minty/main.swift
import Foundation
import MintyCore

do {
    let out = try CLI.run(arguments: CommandLine.arguments)
    print(out, terminator: "")
} catch {
    fputs("error: \(error)\n", stderr)
    exit(1)
}
