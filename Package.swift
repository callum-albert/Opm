// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "OMPDesktop", platforms: [.macOS("27.0")], products: [.executable(name: "OMP", targets: ["OMPDesktop"])], targets: [.executableTarget(name: "OMPDesktop"), .testTarget(name: "OMPDesktopTests", dependencies: ["OMPDesktop"])], swiftLanguageModes: [.v5])
