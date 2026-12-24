// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Sally",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "SallyCore"),
        // Runs the Cohere speech model. An official transcribe.cpp release, pinned by checksum.
        .binaryTarget(
            name: "CTranscribe",
            url: "https://github.com/handy-computer/transcribe.cpp/releases/download/v0.6.0/TranscribeCpp.xcframework.zip",
            checksum: "f28118bb9223a5165319fff039af5ba0c8d645b55840ea9644c7d9ca88363ccd"
        ),
        .executableTarget(name: "Sally", dependencies: ["SallyCore", "CTranscribe"], linkerSettings: [
            .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
        ]),
        .testTarget(name: "SallyCoreTests", dependencies: ["SallyCore"])
    ],
    swiftLanguageModes: [.v5]
)
