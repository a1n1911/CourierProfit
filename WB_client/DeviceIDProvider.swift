import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum DeviceIDProvider {
    static func current() -> String {
        if let storedID = KeychainStore.load(.deviceID), !storedID.isEmpty {
            return storedID
        }

        let resolvedID = systemDeviceID() ?? UUID().uuidString.lowercased()
        KeychainStore.save(.deviceID, value: resolvedID)
        return resolvedID
    }

    private static func systemDeviceID() -> String? {
#if canImport(UIKit)
        return UIDevice.current.identifierForVendor?.uuidString.lowercased()
#else
        return nil
#endif
    }
}
