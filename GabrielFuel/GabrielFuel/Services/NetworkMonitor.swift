import Foundation
import Network

/// Publishes real-time online/offline status using `NWPathMonitor`.
/// Injected as an `@EnvironmentObject` so any view can react to connectivity changes.
/// The `AddFoodSheet` uses this to suppress OpenFoodFacts requests and show an offline banner.
class NetworkMonitor: ObservableObject {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.gabrielfuel.network")

    @Published var isConnected: Bool = true

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.isConnected = path.status == .satisfied
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}
