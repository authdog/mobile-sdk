// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Authdog",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
    ],
    products: [
        .library(name: "Authdog", targets: ["Authdog"]),
    ],
    targets: [
        .target(
            name: "Authdog",
            path: "ios/Sources/Authdog"
        ),
        .executableTarget(
            name: "AuthdogSelfTest",
            dependencies: ["Authdog"],
            path: "ios/Tests/AuthdogSelfTest"
        ),
    ]
)
