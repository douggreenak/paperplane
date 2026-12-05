// The keychain only exists on Apple platforms; the server never needs this.
#if canImport(Security)
    import Foundation
    import Security

    /// The access token for the user's server, kept in this device's keychain.
    public enum ServerCredentials {
        private static var query: [CFString: Any] {
            [kSecClass: kSecClassGenericPassword, kSecAttrService: "paperplane.server", kSecAttrAccount: "token"]
        }

        public static func token() -> String? {
            var search = query
            search[kSecReturnData] = true
            var found: CFTypeRef?
            guard SecItemCopyMatching(search as CFDictionary, &found) == errSecSuccess, let data = found as? Data
            else { return nil }
            return String(data: data, encoding: .utf8)
        }

        /// Nil removes it. Returns false when the keychain refused.
        @discardableResult
        public static func setToken(_ token: String?) -> Bool {
            SecItemDelete(query as CFDictionary)
            guard let token else { return true }
            var item = query
            item[kSecValueData] = Data(token.utf8)
            // Readable in the background once the device has been unlocked, and never copied to another device.
            item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        }
    }
#endif
