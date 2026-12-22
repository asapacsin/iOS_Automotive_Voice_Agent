import Combine
import CoreLocation
import Foundation
import NovaKit

/// F-16a: the When In Use state for 设置 → 位置来源; asks once when 手机定位 is chosen.
@MainActor
public final class LocationPermission: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published private var status: CLAuthorizationStatus

    override public init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    public var denied: Bool { status == .denied || status == .restricted }

    /// The 设置 row's value in the run's pack (F-27 §4 item 2, T-096i).
    public func label(_ pack: LanguagePack) -> String {
        switch status {
        case .notDetermined: pack.settings.notAsked
        case .denied, .restricted: pack.settings.notAllowed
        default: pack.settings.allowed
        }
    }

    public func request() {
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.status = status }
    }
}
