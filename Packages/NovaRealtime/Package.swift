// swift-tools-version: 6.0
// NovaRealtime adapter (specs/ios-architecture.md §3). Foundation only, testable on macOS and Linux.
import PackageDescription

let package = Package(
    name: "NovaRealtime",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "NovaRealtime", targets: ["NovaRealtime"])],
    dependencies: [.package(path: "../NovaCore")],
    targets: [
        .target(name: "NovaRealtime", dependencies: [
            .product(name: "NovaKit", package: "NovaCore"),
            .product(name: "NovaPorts", package: "NovaCore"),
            .product(name: "NovaVoice", package: "NovaCore"),
        ]),
        .testTarget(name: "NovaRealtimeTests", dependencies: [
            "NovaRealtime",
            .product(name: "NovaVoice", package: "NovaCore"),
            // F-18 §47 (T-046zj): the executor and the card introduction over the Tavily client.
            .product(name: "NovaTools", package: "NovaCore"),
            .product(name: "NovaNav", package: "NovaCore"),
        ]),
    ]
)
