// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SedentaryTimer",
    platforms: [
        .macOS("14.0")
    ],
    targets: [
        .executableTarget(
            name: "SedentaryTimer",
            path: "Sources"
        )
    ]
)
