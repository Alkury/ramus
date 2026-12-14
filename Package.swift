// swift-tools-version:6.0
import PackageDescription

// Ramus for macOS — native Swift port of https://github.com/Vitaliy-Yakovchuk/ramus (GPL-3.0).
// Dependency direction (lower may never import higher):
//   RamusCore <- RamusAttributes <- RamusEval <- RamusIDEF0 <- RamusReports/RamusCharts/RamusExcel <- RamusNet <- RamusUI <- RamusApp   (RamusDesign: tokens + icons, no backend deps)
let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Ramus",
    defaultLocalization: "en",
    platforms: [.macOS("27.0")],
    products: [
        .executable(name: "Ramus", targets: ["RamusApp"]),
        .executable(name: "ramus-cli", targets: ["ramus-cli"]),
        .executable(name: "ramus-mcp", targets: ["ramus-mcp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.0"),
    ],
    targets: [
        .target(name: "RamusCore", dependencies: ["ZIPFoundation", "Yams"], swiftSettings: v5),
        .target(name: "RamusAttributes", dependencies: ["RamusCore"], swiftSettings: v5),
        .target(name: "RamusEval", dependencies: ["RamusCore", "RamusAttributes"], swiftSettings: v5),
        .target(name: "RamusIDEF0", dependencies: ["RamusCore", "RamusAttributes", "RamusEval"], swiftSettings: v5),
        .target(name: "RamusReports", dependencies: ["RamusCore", "RamusAttributes", "RamusEval", "RamusIDEF0"], swiftSettings: v5),
        .target(name: "RamusCharts", dependencies: ["RamusCore", "RamusAttributes", "RamusEval"], swiftSettings: v5),
        .target(name: "RamusExcel", dependencies: ["RamusCore", "RamusAttributes", "ZIPFoundation"], swiftSettings: v5),
        .target(name: "RamusNet", dependencies: ["RamusCore", "RamusAttributes", "RamusEval", "RamusIDEF0", "RamusReports", "RamusCharts"], swiftSettings: v5),
        .target(name: "RamusWorkspace", dependencies: ["RamusCore", "RamusAttributes", "RamusEval", "RamusIDEF0", "RamusReports", "RamusCharts", "RamusExcel"], swiftSettings: v5),
        .testTarget(name: "RamusWorkspaceTests", dependencies: ["RamusWorkspace"], swiftSettings: v5),
        .target(name: "RamusAgent", dependencies: ["RamusCore", "RamusAttributes", "RamusEval", "RamusIDEF0", "RamusReports", "RamusCharts", "RamusExcel", "RamusWorkspace"], swiftSettings: v5),
        .executableTarget(name: "ramus-mcp", dependencies: ["RamusAgent"], swiftSettings: v5),
        .testTarget(name: "RamusAgentTests", dependencies: ["RamusAgent", "RamusIDEF0"], swiftSettings: v5),
        .target(name: "RamusDesign", swiftSettings: v5),
        .executableTarget(name: "RamusPreview", dependencies: ["RamusDesign"], swiftSettings: v5),
        .executableTarget(name: "ramus-design-tool", dependencies: ["RamusDesign"], swiftSettings: v5),
        .target(name: "RamusUI", dependencies: ["RamusDesign", "RamusWorkspace", "RamusAgent", "RamusCore", "RamusAttributes", "RamusEval", "RamusIDEF0", "RamusReports", "RamusCharts", "RamusExcel", "RamusNet"], resources: [.process("Resources")], swiftSettings: v5),
        .executableTarget(name: "RamusApp", dependencies: ["RamusUI"], swiftSettings: v5),
        .executableTarget(name: "ramus-cli", dependencies: ["RamusCore", "RamusAttributes", "RamusEval", "RamusIDEF0", "RamusReports", "RamusCharts"], swiftSettings: v5),
        .testTarget(name: "RamusCoreTests", dependencies: ["RamusCore"], swiftSettings: v5),
        .testTarget(name: "RamusAttributesTests", dependencies: ["RamusAttributes"], swiftSettings: v5),
        .testTarget(name: "RamusEvalTests", dependencies: ["RamusEval"], swiftSettings: v5),
        .testTarget(name: "RamusIDEF0Tests", dependencies: ["RamusIDEF0"], swiftSettings: v5),
        .testTarget(name: "RamusReportsTests", dependencies: ["RamusReports"], swiftSettings: v5),
        .testTarget(name: "RamusChartsTests", dependencies: ["RamusCharts"], swiftSettings: v5),
        .testTarget(name: "RamusExcelTests", dependencies: ["RamusExcel"], swiftSettings: v5),
        .testTarget(name: "RamusNetTests", dependencies: ["RamusNet"], swiftSettings: v5),
        .testTarget(name: "RamusUITests", dependencies: ["RamusUI"], swiftSettings: v5),
    ]
)
