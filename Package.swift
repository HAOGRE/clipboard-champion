// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClipboardChampion",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ClipboardChampion", targets: ["ClipboardChampion"])
    ],
    targets: [
        .executableTarget(
            name: "ClipboardChampion",
            path: "Sources/ClipboardChampion",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Vision"),
                .linkedFramework("Carbon")
            ]
        ),
        .testTarget(
            name: "ClipboardChampionTests",
            dependencies: ["ClipboardChampion"],
            path: "Tests/ClipboardChampionTests"
        )
    ]
)
