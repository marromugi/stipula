import Foundation
import Security
import Stipula
import os

/// Keeps the token on this iPhone alone.
struct Keychain: TokenStore {
  private var place: [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword, kSecAttrService: "com.marromugi.stipula",
      kSecAttrAccount: "session",
    ]
  }

  func read() -> String? {
    let query = place.merging([kSecReturnData: true]) { $1 }
    var found: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &found)
    if status != errSecItemNotFound { check(status, "read") }
    return (found as? Data).flatMap { String(data: $0, encoding: .utf8) }
  }
  func save(_ token: String) {
    clear()
    let item = place.merging([
      kSecValueData: Data(token.utf8),
      kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]) { $1 }
    check(SecItemAdd(item as CFDictionary, nil), "saved")
  }
  func clear() {
    let status = SecItemDelete(place as CFDictionary)
    if status != errSecItemNotFound { check(status, "cleared") }
  }
  private func check(_ status: OSStatus, _ what: String) {
    guard status != errSecSuccess else { return }
    Logger(subsystem: "com.marromugi.stipula", category: "keychain")
      .error("The token could not be \(what, privacy: .public): \(status)")
  }
}
