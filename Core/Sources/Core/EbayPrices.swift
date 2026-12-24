import Foundation

/// The `ebay_prices` tool: Claude asks for an item, the app looks it up with eBay's Browse API
/// and hands back a short price summary. Browse only covers items for sale now, not sold ones.
enum EbayPrices {
  static let toolName = "ebay_prices"

  static let tool: [String: Any] = [
    "name": toolName,
    "description": """
      Looks up items listed for sale on eBay in the US right now and returns how many there are, \
      their asking prices with shipping (lowest, typical range, highest) and a few example titles. \
      These are asking prices, not sold prices. Search specifically, such as brand, model and size.
      """,
    "input_schema": [
      "type": "object",
      "properties": [
        "query": ["type": "string", "description": "What to search eBay for, e.g. \"Yeti Rambler 20 oz tumbler\"."],
        "condition": [
          "type": "string", "enum": ["any", "new", "used"],
          "description": "Only new or only used listings. Defaults to any.",
        ],
      ],
      "required": ["query"],
    ],
    // Inputs stream as they're written; `input(from:)` checks them before use.
    "eager_input_streaming": true,
  ]

  struct Input: Equatable {
    var query: String
    var condition: String
  }

  /// Checks what Claude sent. Returns nil when it isn't usable.
  static func input(from value: Any?) -> Input? {
    guard let fields = value as? [String: Any],
      let query = (fields["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
      !query.isEmpty, query.count <= 300
    else { return nil }
    let condition = fields["condition"] as? String ?? "any"
    guard ["any", "new", "used"].contains(condition) else { return nil }
    return Input(query: query, condition: condition)
  }

  // MARK: Browse API

  static let tokenURL = URL(string: "https://api.ebay.com/identity/v1/oauth2/token")!
  static let tokenBody = "grant_type=client_credentials&scope=https%3A%2F%2Fapi.ebay.com%2Foauth%2Fapi_scope"

  static func searchURL(for input: Input) -> URL {
    // Fixed-price only: auctions show starting bids, not what things go for.
    var filters = ["buyingOptions:{FIXED_PRICE}", "priceCurrency:USD"]
    if input.condition == "new" { filters.append("conditions:{NEW}") }
    if input.condition == "used" { filters.append("conditions:{USED}") }
    var components = URLComponents(string: "https://api.ebay.com/buy/browse/v1/item_summary/search")!
    components.queryItems = [
      URLQueryItem(name: "q", value: input.query),
      URLQueryItem(name: "filter", value: filters.joined(separator: ",")),
      URLQueryItem(name: "limit", value: "50"),
    ]
    return components.url!
  }

  /// Boils a Browse API response down to what Claude needs, as JSON text.
  static func summary(from data: Data) throws -> String {
    guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      throw ClaudeError(message: "eBay sent something unexpected.")
    }
    let items = json["itemSummaries"] as? [[String: Any]] ?? []
    var listings: [(title: String, price: Double, condition: String)] = []
    for item in items {
      guard let price = money(item["price"]) else { continue }
      let shipping = money((item["shippingOptions"] as? [[String: Any]])?.first?["shippingCost"]) ?? 0
      listings.append((item["title"] as? String ?? "", price + shipping, item["condition"] as? String ?? ""))
    }

    var result: [String: Any] = ["listings_found": json["total"] as? Int ?? listings.count]
    if listings.isEmpty {
      result["note"] = "No fixed-price listings matched. Try a broader search."
    } else {
      let prices = listings.map(\.price).sorted()
      result["listings_priced"] = prices.count
      result["asking_price_usd_with_shipping"] = [
        "lowest": round2(prices[0]),
        "p25": round2(percentile(prices, 0.25)),
        "median": round2(percentile(prices, 0.5)),
        "p75": round2(percentile(prices, 0.75)),
        "highest": round2(prices[prices.count - 1]),
      ]
      result["examples"] = listings.prefix(8).map { listing -> [String: Any] in
        ["title": listing.title, "price_usd": round2(listing.price), "condition": listing.condition]
      }
    }
    let output = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
    return String(decoding: output, as: UTF8.self)
  }

  private static func money(_ value: Any?) -> Double? {
    guard let amount = value as? [String: Any] else { return nil }
    if let text = amount["value"] as? String { return Double(text) }
    return amount["value"] as? Double
  }

  /// Linear interpolation between the nearest ranks. `sorted` must not be empty.
  static func percentile(_ sorted: [Double], _ fraction: Double) -> Double {
    let position = fraction * Double(sorted.count - 1)
    let lower = Int(position.rounded(.down))
    let upper = min(lower + 1, sorted.count - 1)
    return sorted[lower] + (sorted[upper] - sorted[lower]) * (position - Double(lower))
  }

  private static func round2(_ value: Double) -> Double { (value * 100).rounded() / 100 }
}
