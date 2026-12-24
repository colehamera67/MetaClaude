import Foundation
import Security

/// Keeps keys in the iPhone's keychain, on this device only.
enum Keychain {
  enum Item: String {
    case claudeAPIKey = "claude-api-key"
    case ebayClientID = "ebay-client-id"
    case ebayClientSecret = "ebay-client-secret"
  }

  private static func query(_ item: Item) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "GlassesAsk",
      kSecAttrAccount as String: item.rawValue,
    ]
  }

  static var apiKey: String? { Keychain.get(.claudeAPIKey) }

  static func setAPIKey(_ key: String?) -> Bool { Keychain.set(key, for: .claudeAPIKey) }

  static func get(_ item: Item) -> String? {
    var lookup = query(item)
    lookup[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  /// Passing nil removes the value.
  static func set(_ value: String?, for item: Item) -> Bool {
    let removed = SecItemDelete(query(item) as CFDictionary)
    guard let value else { return removed == errSecSuccess || removed == errSecItemNotFound }
    var entry = query(item)
    entry[kSecValueData as String] = Data(value.utf8)
    entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    return SecItemAdd(entry as CFDictionary, nil) == errSecSuccess
  }
}
