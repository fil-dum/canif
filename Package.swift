// swift-tools-version: 6.2
import PackageDescription

/// L'île, commune à canif et à Murmure.
let island = Target.Dependency.product(name: "IslandKit", package: "murmure")
/// La dictée au complet, commune à canif et à Murmure.
let dictation = Target.Dependency.product(name: "MurmureUI", package: "murmure")

let package = Package(
    name: "Canif",
    defaultLocalization: "fr",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Canif", targets: ["Canif"]),
        .library(name: "CanifKit", targets: ["CanifKit"]),
    ],
    dependencies: [
        // Dépôt local, à côté de celui-ci: la dictée et l'île.
        .package(path: "../murmure"),
    ],
    targets: [
        .target(name: "CanifKit", dependencies: [island], path: "Sources/CanifKit"),
        .executableTarget(name: "Canif", dependencies: ["CanifKit", island, dictation], path: "Sources/Canif"),
        // Lancé par Claude Code à chaque étape d'une session: prévient canif (module Claude).
        .executableTarget(name: "claude-signal", path: "Sources/ClaudeSignal"),
        .testTarget(name: "CanifKitTests", dependencies: ["CanifKit", island, dictation], path: "Tests/CanifKitTests"),
    ],
    swiftLanguageModes: [.v5]
)
