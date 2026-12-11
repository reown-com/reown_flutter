// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

// Yttrium no longer ships a YttriumUtils product (since 0.10.61), so this package declares it:
// the binary from the Yttrium release assets plus the Swift bindings from the same release,
// vendored in Sources/YttriumUtils. Both must come from the same release, or uniffi fails at
// runtime with apiChecksumMismatch. Update them with scripts/update-yttrium.sh, which also
// moves walletconnect_pay's Package.swift to the same Yttrium version.
//
// The CocoaPods path (../reown_yttrium_utils.podspec) stays on YttriumUtilsWrapper 0.10.59,
// the last version published to trunk, so the two dependency managers use different versions.

let package = Package(
  name: "reown_yttrium_utils",
  platforms: [
    .iOS("13.0")
  ],
  products: [
    .library(name: "reown-yttrium-utils", targets: ["reown_yttrium_utils"])
  ],
  targets: [
    .binaryTarget(
      name: "YttriumUtilsXCFramework",
      url: "https://github.com/reown-com/yttrium/releases/download/0.10.61/libyttrium-utils.xcframework.zip",
      checksum: "83389a7c864791597cf970f74e91742313a690c8b31e3a70de3e00b906256ccc"
    ),
    .target(
      name: "YttriumUtils",
      dependencies: ["YttriumUtilsXCFramework"]
    ),
    .target(
      name: "reown_yttrium_utils",
      dependencies: ["YttriumUtils"],
      resources: [
        .process("PrivacyInfo.xcprivacy")
      ]
    ),
  ]
)
