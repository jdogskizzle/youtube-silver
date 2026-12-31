// swift-tools-version:5.7
// Lets the response parsing be tested quickly on Linux. The app itself is
// built from project.yml and compiles the same files directly.
import PackageDescription

let package = Package(
    name: "SilverCore",
    targets: [
        .target(name: "SilverCore", path: "Silver/Core"),
        .testTarget(
            name: "SilverCoreTests", dependencies: ["SilverCore"],
            path: "tests/Core", resources: [.copy("Fixtures")]),
    ]
)
