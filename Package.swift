// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClipSlice",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "ClipSlice", targets: ["ClipSlice"])
    ],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/DockProgress", from: "4.2.0")
    ],
    targets: [
        .executableTarget(
            name: "ClipSlice",
            dependencies: [
                .product(name: "DockProgress", package: "DockProgress")
            ],
            path: "Sources/ClipSlice",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("UserNotifications")
            ]
        )
    ]
)
