// swift-tools-version: 5.9
import PackageDescription

// The iPhone side of the PhotoLinkGuest plugin. `npx cap sync ios` points the Capacitor dependency
// at the installed @capacitor/ios.
let package = Package(
    name: "CreativemediaPhotolinkGuest",
    platforms: [.iOS(.v16)],
    products: [
        .library(
            name: "CreativemediaPhotolinkGuest",
            targets: ["PhotoLinkGuestPlugin"])
    ],
    dependencies: [
        .package(name: "capacitor-ios", path: "../../ios/App/CapApp-SPM/symlinks/capacitor-ios")
    ],
    targets: [
        .target(
            name: "PhotoLinkGuestPlugin",
            dependencies: [
                .product(name: "Capacitor", package: "capacitor-ios")
            ],
            path: "ios/Sources/PhotoLinkGuestPlugin")
    ]
)
