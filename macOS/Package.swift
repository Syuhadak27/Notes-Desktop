// swift-tools-version:5.8
import PackageDescription

let package = Package(
    name: "MyNote",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "MyNoteKit", path: "Sources"),
        .executableTarget(
            name: "MyNote",
            dependencies: ["MyNoteKit"],
            path: "AppMain"
        ),
        .testTarget(
            name: "MyNoteKitTests",
            dependencies: ["MyNoteKit"],
            path: "Tests/MyNoteKitTests",
            resources: [.copy("Fixtures")]
        )
    ]
)
