import Foundation

/// Calls eBay's Browse API with the keys from Settings. The access token is reused until it expires.
@MainActor
final class EbayClient {
  private var token: String?
  private var tokenExpiry = Date.distantPast

  static var isConfigured: Bool { Keychain.get(.ebayClientID) != nil && Keychain.get(.ebayClientSecret) != nil }

  func prices(for input: EbayPrices.Input) async throws -> String {
    var request = URLRequest(url: EbayPrices.searchURL(for: input), timeoutInterval: 20)
    request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
    request.setValue("EBAY_US", forHTTPHeaderField: "X-EBAY-C-MARKETPLACE-ID")
    let (data, response) = try await URLSession.shared.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    if status == 401 { token = nil }
    guard status == 200 else { throw ClaudeError(message: "eBay search failed (\(status)).") }
    return try EbayPrices.summary(from: data)
  }

  func forgetToken() { token = nil }

  private func accessToken() async throws -> String {
    if let token, Date() < tokenExpiry { return token }
    guard let id = Keychain.get(.ebayClientID), let secret = Keychain.get(.ebayClientSecret) else {
      throw ClaudeError(message: "Add your eBay keys in Settings.")
    }
    var request = URLRequest(url: EbayPrices.tokenURL, timeoutInterval: 20)
    request.httpMethod = "POST"
    request.setValue("Basic \(Data("\(id):\(secret)".utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(EbayPrices.tokenBody.utf8)
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      let newToken = json["access_token"] as? String
    else {
      throw ClaudeError(message: "eBay didn't accept the keys in Settings. Use the Production App ID and Cert ID.")
    }
    let lifetime = json["expires_in"] as? Double ?? 7200
    token = newToken
    tokenExpiry = Date().addingTimeInterval(lifetime - 120)
    return newToken
  }
}
