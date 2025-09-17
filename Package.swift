// swift-tools-version: 5.9
// Swiftのツールバージョンを指定。ビルドに使用するSwiftのバージョンを示す。
import PackageDescription
// PackageDescriptionモジュールをインポート。パッケージの定義に必要。

let package = Package(
    name: "CellularHTTP",                  // パッケージの名前を指定
    platforms: [.iOS(.v14)],               // 対応するプラットフォームとバージョンを指定
    products: [
        // パッケージが提供するプロダクト（ライブラリや実行ファイル）を定義
        .library(name: "CellularHTTP", targets: ["CellularHTTP"])  // ライブラリの名前と対象ターゲットを指定
    ],
    targets: [
        // パッケージのビルドターゲットを定義
        .target(
            name: "CellularHTTP",          // ターゲットの名前
            dependencies: [],              // 他のターゲットやパッケージへの依存関係
            path: "Sources/CellularHTTP", // ソースコードのパス
            linkerSettings: [.linkedFramework("Network")] // リンカー設定。使用するフレームワークを指定
        )
    ]
)
