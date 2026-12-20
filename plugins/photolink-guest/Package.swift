// swift-tools-version: 5.9
import PackageDescription

// The iPhone side of the PhotoLinkGuest plugin. `npx cap sync ios` points the Capacitor dependency
// at the installed @capacitor/ios. PhotoLinkGuestCore (which photo addresses are fetched, saved
// photos' names) is its own package, with no Capacitor, so its tests run with `swift test` on a Mac.
let package = Package(
    name: "CreativemediaPhotolinkGuest",
    platforms: [.iOS(.v16)],
    products: [
        .library(
            name: "CreativemediaPhotolinkGuest",
            targets: ["PhotoLinkGuestPlugin"])
    ],
    dependencies: [
        .package(name: "capacitor-ios", path: "../../ios/App/CapApp-SPM/symlinks/capacitor-ios"),
        .package(path: "ios/PhotoLinkGuestCore")
    ],
    targets: [
        .target(
            name: "PhotoLinkGuestPlugin",
            dependencies: [
                .product(name: "Capacitor", package: "capacitor-ios"),
                .product(name: "PhotoLinkGuestCore", package: "PhotoLinkGuestCore")
            ],
            path: "ios/Sources/PhotoLinkGuestPlugin")
    ]
)
