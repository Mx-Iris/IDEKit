// swift-tools-version: 6.2
import Foundation
import PackageDescription

let usingLocalDependencies = Context.environment["USING_LOCAL_DEPENDENCIES"] == "1"

extension Package.Dependency {
    enum LocalCandidate {
        case package(
            path: String,
            isEnabled: Bool = usingLocalDependencies,
            traits: Set<PackageDescription.Package.Dependency.Trait> = [.defaults]
        )
    }

    static func resolvingLocal(
        _ candidates: LocalCandidate...,
        remote: Package.Dependency
    ) -> Package.Dependency {
        let manifestPath = #filePath
        let isClonedDependency = manifestPath.contains("/checkouts/")
            || manifestPath.contains("/SourcePackages/")
            || manifestPath.contains("/.build/")
        if isClonedDependency {
            return remote
        }
        let manifestDirectory = URL(fileURLWithPath: manifestPath).deletingLastPathComponent()
        for candidate in candidates {
            switch candidate {
            case let .package(relativePath, isEnabled, traits):
                guard isEnabled else { continue }
                let resolvedURL = URL(fileURLWithPath: relativePath, relativeTo: manifestDirectory).standardizedFileURL
                if FileManager.default.fileExists(atPath: resolvedURL.path) {
                    return .package(path: resolvedURL.path, traits: traits)
                }
            }
        }
        return remote
    }
}

let uiFoundationTraits: Set<PackageDescription.Package.Dependency.Trait> = [
    "AppKitPlus",
    .trait(name: "AppleInternal", condition: .when(traits: ["AppleInternal"])),
]

let package = Package(
    name: "IDEKit",
    // The platforms besides macOS are for IDEKitCore, which has no AppKit in it; the IDEKit product
    // builds for macOS only, so a package for several platforms takes it with a platform condition.
    platforms: [
        .macOS(.v14), .iOS(.v17), .macCatalyst(.v17), .tvOS(.v17), .visionOS(.v1),
    ],
    products: [
        .library(
            name: "IDEKitCore",
            targets: ["IDEKitCore"]
        ),
        .library(
            name: "IDEKit",
            targets: ["IDEKit"]
        ),
    ],
    traits: [
        .trait(
            name: "AppleInternal",
            description: "Enable UIFoundation AppleInternal capabilities (ScrollPocketBarView, vibrancy compositing filters and the edge effect of the editor bottom bar)."
        ),
        .default(enabledTraits: ["AppleInternal"]),
    ],
    dependencies: [
        .resolvingLocal(
            .package(path: "../UIFoundation", traits: uiFoundationTraits),
            .package(path: "../../Multi/UIFoundation", traits: uiFoundationTraits),
            .package(path: "../../../../Multi/UIFoundation", traits: uiFoundationTraits),
            remote: .package(
                url: "https://github.com/Mx-Iris/UIFoundation",
                from: "0.56.0",
                traits: uiFoundationTraits
            )
        ),
        .package(
            url: "https://github.com/AppKitSupportProgram/AppKitPlus-Release",
            from: "0.31.0"
        ),
    ],
    targets: [
        .target(
            name: "IDEKitCore"
        ),
        .target(
            name: "IDEKit",
            dependencies: [
                "IDEKitCore",
                .product(name: "UIFoundation", package: "UIFoundation"),
                .product(name: "UIFoundationToolbox", package: "UIFoundation"),
                .product(name: "AppKitPlus", package: "AppKitPlus-Release"),
            ]
        ),
        .target(
            name: "TestingSupport",
            dependencies: [
                "IDEKitCore",
                "IDEKit",
            ],
            path: "Tests/TestingSupport"
        ),
        .testTarget(
            name: "TestingSupportTests",
            dependencies: [
                "TestingSupport",
            ]
        ),
        .testTarget(
            name: "IDEKitCoreTests",
            dependencies: [
                "IDEKitCore",
            ]
        ),
        .testTarget(
            name: "IDEKitTests",
            dependencies: [
                "IDEKit",
                "TestingSupport",
                .product(name: "AppKitPlus", package: "AppKitPlus-Release"),
                .product(name: "UIFoundation", package: "UIFoundation"),
            ]
        ),
    ]
)
