// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "Whichbit",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Whichbit"),
        .testTarget(name: "WhichbitTests", dependencies: ["Whichbit"])
    ]
)
