import Network

public final class CellularPathMonitor {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "cellularhttp.pathmonitor")

    public init() {}
    public func start(log: @escaping (String) -> Void = { print($0) }) {
        monitor.pathUpdateHandler = { path in
            log("Path status=\(path.status) ipv4=\(path.supportsIPv4) ipv6=\(path.supportsIPv6)")
            log("  wifi available=\(path.availableInterfaces.contains { $0.type == .wifi }) usesWifi=\(path.usesInterfaceType(.wifi))")
            log("  cell available=\(path.availableInterfaces.contains { $0.type == .cellular }) usesCell=\(path.usesInterfaceType(.cellular))")
            log("  expensive=\(path.isExpensive) constrained=\(path.isConstrained)")
        }
        monitor.start(queue: queue)
    }
    public func stop() { monitor.cancel() }
}
