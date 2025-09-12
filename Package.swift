// swift-tools-version:6.1
import PackageDescription

let package = Package(
    name: "Minty",
    platforms: [.macOS(.v12)],
    products: [
        // executable product called `minty`
        .executable(name: "minty", targets: ["Minty"]),

        // library product for the core code
        .library(name: "MintyCore", targets: ["MintyCore"]),
    ],
    dependencies: [
        // optional; keep if you use ArgumentParser later
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.2.0"),
    ],
    targets: [
        // core library: PackService, FailuresService, CLI.run
        .target(
            name: "MintyCore",
            path: "Sources/MintyCore"
        ),

        // thin executable: only main.swift, depends on MintyCore
        .executableTarget(
            name: "Minty",
            dependencies: [
                "MintyCore",
            ],
            path: "Sources/Minty"
        ),

        // tests for the core
        .testTarget(
            name: "MintyTests",
            dependencies: ["MintyCore"],
            path: "Tests/MintyTests",
            resources: [
                .copy("Fixtures")
            ]
        ),
    ]
)
