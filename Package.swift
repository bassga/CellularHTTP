// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CellularHTTP",
    platforms: [.iOS(.v14)],
    products: [
        .library(name: "CellularHTTP", targets: ["CellularHTTP"])
    ],
    targets: [
        .target(
            name: "CellularHTTP",
            dependencies: [],
            path: "Sources/CellularHTTP",
            linkerSettings: [.linkedFramework("Network")]
        )
    ]
)
