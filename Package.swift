// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MchoseBattery",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "MchoseBattery", targets: ["MchoseBattery"])
    ],
    targets: [
        .executableTarget(name: "MchoseBattery")
    ]
)
