// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TokenBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "TokenBarCore",
            targets: ["TokenBarCore"]
        ),
        .executable(
            name: "TokenBar",
            targets: ["TokenBar"]
        )
    ],
    targets: [
        .target(
            name: "TokenBarCore",
            path: "Sources/TokenBarCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "TokenBar",
            dependencies: ["TokenBarCore"],
            path: "Sources/TokenBar"
        ),
        .testTarget(
            name: "TokenBarTests",
            dependencies: ["TokenBarCore"],
            path: "Tests/TokenBarTests"
        )
    ]
)
