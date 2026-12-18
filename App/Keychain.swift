import Foundation
import Security

/// Keeps the API key in the iPhone's keychain, on this device only.
enum Keychain {
  private static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "GlassesAsk",
      kSecAttrAccount as String: "claude-api-key",
    ]
  }

  static var apiKey: String? {
    var lookup = query
    lookup[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  /// Passing nil removes the key.
  static func setAPIKey(_ key: String?) -> Bool {
    let removed = SecItemDelete(query as CFDictionary)
    guard let key else { return removed == errSecSuccess || removed == errSecItemNotFound }
    var item = query
    item[kSecValueData as String] = Data(key.utf8)
    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
  }
}
