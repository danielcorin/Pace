// swift-tools-version: 5.9
import PackageDescription

/// The panel that walks someone through adding an app to a System Settings privacy list
/// (Accessibility, Input Monitoring, Screen Recording) by dragging it in. Shared by the apps in
/// this monorepo; public apps in their own repositories keep their own.
let package = Package(
    name: "PermissionGuide",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "PermissionGuide", targets: ["PermissionGuide"]),
    ],
    targets: [
        .target(name: "PermissionGuide"),
        .testTarget(name: "PermissionGuideTests", dependencies: ["PermissionGuide"]),
    ]
)
