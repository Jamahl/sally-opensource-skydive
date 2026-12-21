// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Sally",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "SallyCore"),
        .executableTarget(name: "Sally", dependencies: ["SallyCore"]),
        .testTarget(name: "SallyCoreTests", dependencies: ["SallyCore"])
    ],
    swiftLanguageModes: [.v5]
)
