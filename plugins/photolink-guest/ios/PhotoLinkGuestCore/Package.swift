// swift-tools-version: 5.9
import PackageDescription

// The PhotoLinkGuest plugin's own logic, with no Capacitor or Photos code: which photo addresses may
// be fetched, and the names saved photos get. The same as the Android plugin's PhotoFiles, test for
// test. Run the tests on a Mac with `swift test`.
let package = Package(
    name: "PhotoLinkGuestCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "PhotoLinkGuestCore", targets: ["PhotoLinkGuestCore"])
    ],
    targets: [
        .target(name: "PhotoLinkGuestCore"),
        .testTarget(name: "PhotoLinkGuestCoreTests", dependencies: ["PhotoLinkGuestCore"])
    ]
)
