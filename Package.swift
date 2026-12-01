// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PDFPro",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PDFPro", targets: ["PDFPro"])
    ],
    targets: [
        .executableTarget(
            name: "PDFPro",
            path: "Sources/PDFPro",
            linkerSettings: [
                .linkedFramework("PDFKit"),
                .linkedFramework("Vision"),
                .linkedFramework("Security"),
            ]
        )
    ]
)
