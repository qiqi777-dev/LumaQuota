// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LumaQuota",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "LumaQuota", targets: ["LumaQuota"])
    ],
    targets: [
        .executableTarget(
            name: "LumaQuota",
            path: "Sources/LumaQuota",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CFNetwork"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("Security"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
