// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "OMPDesktop",
    platforms: [.macOS("27.0")],
    products: [.executable(name: "OMP", targets: ["OMPDesktop"])],
    dependencies: [.package(url: "https://github.com/mgriebling/SwiftMath", from: "1.8.0")],
    targets: [
        .executableTarget(name: "OMPDesktop", dependencies: [.product(name: "SwiftMath", package: "SwiftMath")]),
        .testTarget(name: "OMPDesktopTests", dependencies: ["OMPDesktop"]),
    ],
    swiftLanguageModes: [.v5]
)
