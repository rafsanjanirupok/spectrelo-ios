// swift-tools-version: 6.2
import PackageDescription

// Models, network, dates and planner logic, with no screen code: tested on any Mac with only the Command Line Tools.
let package = Package(
    name: "SpectreloCore",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [.library(name: "SpectreloCore", targets: ["SpectreloCore"])],
    targets: [
        .target(name: "SpectreloCore"),
        .testTarget(name: "SpectreloCoreTests", dependencies: ["SpectreloCore"], resources: [.copy("Fixtures")]),
    ]
)
