// swift-tools-version: 6.0
import PackageDescription

let releaseSettings: [SwiftSetting] = [.unsafeFlags(["-Osize"], .when(configuration: .release))]

let designSystemDocs: [String] = [
    "DesignSystem/README.md",
    "DesignSystem/Components/ActionPillButton/README.md",
    "DesignSystem/Components/CategoryIconBadge/README.md",
    "DesignSystem/Components/GlassIconButton/README.md",
    "DesignSystem/Components/RemoveConfirmationButton/README.md",
    "DesignSystem/Components/StatusBadge/README.md",
    "DesignSystem/Components/StorageBar/README.md",
    "DesignSystem/Components/StorageDisclosureStyle/README.md",
    "DesignSystem/Components/StorageOverviewCard/README.md"
]

let package = Package(
    name: "CodexStorage",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "CodexStorage", targets: ["CodexStorage"]), .executable(name: "StorageAcceptance", targets: ["StorageAcceptance"])],
    targets: [
        .target(name: "StorageCore", swiftSettings: releaseSettings),
        .executableTarget(
            name: "CodexStorage",
            dependencies: ["StorageCore"],
            exclude: designSystemDocs,
            swiftSettings: releaseSettings
        ),
        .executableTarget(
            name: "StorageAcceptance",
            dependencies: ["StorageCore"],
            path: "Tests",
            sources: ["StorageCoreTests"],
            resources: [.copy("Fixtures")]
        )
    ],
    swiftLanguageModes: [.v5]
)
