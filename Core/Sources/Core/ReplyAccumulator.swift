import Foundation

/// Rebuilds Claude's reply from the streamed events. Searching the web can pause a reply partway,
/// and resuming means sending the paused reply back exactly as it arrived.
struct ReplyAccumulator {
  enum Update: Equatable {
    case text(String)
    case searching
  }

  private(set) var blocks: [[String: Any]] = []
  private(set) var stopReason: String?
  private(set) var containerID: String?
  private var partialJSON: [Int: String] = [:]

  /// Reads one line of the stream. Returns what the app should show or say, if anything.
  mutating func handle(line: String) throws -> Update? {
    guard line.hasPrefix("data:") else { return nil }
    let payload = Data(line.dropFirst(5).utf8)
    guard let event = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any] else { return nil }
    let index = event["index"] as? Int ?? 0
    let delta = event["delta"] as? [String: Any] ?? [:]

    switch event["type"] as? String {
    case "message_start":
      noteContainer((event["message"] as? [String: Any])?["container"])
    case "content_block_start":
      guard let block = event["content_block"] as? [String: Any] else { return nil }
      while blocks.count <= index { blocks.append([:]) }
      blocks[index] = block
      if block["type"] as? String == "server_tool_use" { return .searching }
    case "content_block_delta":
      guard blocks.indices.contains(index) else { return nil }
      return apply(delta, to: index)
    case "content_block_stop":
      // Tool inputs arrive as JSON text in pieces; the block needs the parsed object.
      if let json = partialJSON.removeValue(forKey: index), !json.isEmpty, blocks.indices.contains(index),
        let input = try? JSONSerialization.jsonObject(with: Data(json.utf8))
      {
        blocks[index]["input"] = input
      }
    case "message_delta":
      if let reason = delta["stop_reason"] as? String { stopReason = reason }
      noteContainer(delta["container"])
      noteContainer(event["container"])
    case "error":
      let detail = (event["error"] as? [String: Any])?["message"] as? String
      throw ClaudeError(message: detail ?? "The reply was interrupted.")
    default:
      break
    }
    return nil
  }

  private mutating func apply(_ delta: [String: Any], to index: Int) -> Update? {
    switch delta["type"] as? String {
    case "text_delta":
      guard let text = delta["text"] as? String else { return nil }
      blocks[index]["text"] = (blocks[index]["text"] as? String ?? "") + text
      return .text(text)
    case "thinking_delta":
      blocks[index]["thinking"] = (blocks[index]["thinking"] as? String ?? "") + (delta["thinking"] as? String ?? "")
    case "signature_delta":
      blocks[index]["signature"] = delta["signature"]
    case "input_json_delta":
      partialJSON[index, default: ""] += delta["partial_json"] as? String ?? ""
    case "citations_delta":
      guard let citation = delta["citation"] else { return nil }
      blocks[index]["citations"] = (blocks[index]["citations"] as? [Any] ?? []) + [citation]
    default:
      break
    }
    return nil
  }

  private mutating func noteContainer(_ value: Any?) {
    if let id = (value as? [String: Any])?["id"] as? String { containerID = id }
  }
}
