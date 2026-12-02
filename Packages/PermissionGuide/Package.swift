// swift-tools-version: 5.9
import PackageDescription

/// The panel that walks someone through adding an app to a System Settings privacy list
/// (Accessibility, Input Monitoring, Screen Recording) by dragging it in. Shared by every app
/// that needs one of those permissions.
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
