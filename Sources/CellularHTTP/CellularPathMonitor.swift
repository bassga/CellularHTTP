// このクラスはNetwork.frameworkを使用して現在のネットワークパスを監視します。
import Network

public final class CellularPathMonitor {
    // NWPathMonitorのインスタンス。ネットワークパスの変更を監視します。
    private let monitor = NWPathMonitor()
    // ネットワーク監視用のディスパッチキュー。
    private let queue = DispatchQueue(label: "cellularhttp.pathmonitor")

    public init() {}
    // ネットワークパスの監視を開始し、パスの状態変化をログに出力します。
    public func start(log: @escaping (String) -> Void = { print($0) }) {
        monitor.pathUpdateHandler = { path in
            // ネットワークパスのステータス（接続状況）、IPv4/IPv6のサポート状況をログ出力
            log("Path status=\(path.status) ipv4=\(path.supportsIPv4) ipv6=\(path.supportsIPv6)")
            // Wi-Fiインターフェースの利用可否・使用中かどうかをログ出力
            log("  wifi available=\(path.availableInterfaces.contains { $0.type == .wifi }) usesWifi=\(path.usesInterfaceType(.wifi))")
            // セルラーインターフェースの利用可否・使用中かどうかをログ出力
            log("  cell available=\(path.availableInterfaces.contains { $0.type == .cellular }) usesCell=\(path.usesInterfaceType(.cellular))")
            // 通信が高コストかどうか（expensive）、制約があるかどうか（constrained）をログ出力
            log("  expensive=\(path.isExpensive) constrained=\(path.isConstrained)")
        }
        monitor.start(queue: queue)
    }
    // ネットワークパスの監視を停止します。
    public func stop() { monitor.cancel() }
}
