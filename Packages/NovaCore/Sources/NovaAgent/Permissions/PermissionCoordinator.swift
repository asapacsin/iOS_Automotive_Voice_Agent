import NovaKit

/// F-23 / ios-architecture §11.2 (T-063): each permission is asked on its first need, never up front,
/// and a denial is explained with the way to allow it. Pure; the App asks the system.
public enum AppPermission: String, Sendable, Hashable, CaseIterable {
    case microphone, location, contacts, camera
}

public enum PermissionStatus: Sendable, Hashable { case notDetermined, granted, denied }

/// The moment a feature first needs something.
public enum PermissionNeed: Sendable, Hashable {
    case firstTalk, navigationOrWeatherHere, firstCall, firstCameraQuestion

    public var permission: AppPermission {
        switch self {
        case .firstTalk: .microphone
        case .navigationOrWeatherHere: .location
        case .firstCall: .contacts
        case .firstCameraQuestion: .camera
        }
    }
}

public enum PermissionAction: Sendable, Hashable {
    /// Ask the system now (first need, not decided yet).
    case request(AppPermission)
    case proceed
    /// Denied: show this explanation; the rest of the app keeps working.
    case explain(AppPermission, message: String)
}

public enum PermissionCoordinator {
    public static func action(for need: PermissionNeed, status: PermissionStatus, pack: LanguagePack) -> PermissionAction {
        let permission = need.permission
        switch status {
        case .granted: return .proceed
        case .notDetermined: return .request(permission)
        case .denied: return .explain(permission, message: explanation(permission, pack: pack))
        }
    }

    /// F-27 §6 (T-096c): the line in `pack` (`spoken.permission.*`).
    public static func explanation(_ permission: AppPermission, pack: LanguagePack) -> String {
        let words = pack.spoken
        return switch permission {
        case .microphone: words.permissionMicrophone
        case .location: words.permissionLocation
        case .contacts: words.permissionContacts
        case .camera: words.permissionCamera
        }
    }
}
