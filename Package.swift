// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClipboardChampion",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ClipboardChampion", targets: ["ClipboardChampion"])
    ],
    dependencies: [
        .package(url: "https://github.com/MrKai77/Luminare.git", exact: "0.2.0"),
        .package(url: "https://github.com/JohnSundell/Splash.git", from: "0.16.0")
    ],
    targets: [
        .executableTarget(
            name: "ClipboardChampion",
            dependencies: [
                .product(name: "Luminare", package: "Luminare"),
                .product(name: "Splash", package: "Splash")
            ],
            path: "Sources/ClipboardChampion",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Vision"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("CoreImage")
            ]
        ),
        .testTarget(
            name: "ClipboardChampionTests",
            dependencies: ["ClipboardChampion"],
            path: "Tests/ClipboardChampionTests"
        )
    ]
)
