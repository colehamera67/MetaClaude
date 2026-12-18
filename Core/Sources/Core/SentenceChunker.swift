import Foundation

/// Cuts streamed text into sentences so speech can start before the whole reply arrives.
struct SentenceChunker {
  private var buffer = ""

  /// Adds text and returns any sentences it completed.
  mutating func add(_ text: String) -> [String] {
    buffer += text
    var sentences: [String] = []
    var start = buffer.startIndex
    var index = buffer.startIndex
    while index < buffer.endIndex {
      let next = buffer.index(after: index)
      let character = buffer[index]
      // Punctuation only ends a sentence once whitespace follows it, so "$4.50" stays whole.
      let ends =
        character.isNewline
        || (".!?".contains(character) && next < buffer.endIndex && buffer[next].isWhitespace)
      if ends {
        let sentence = buffer[start..<next].trimmingCharacters(in: .whitespacesAndNewlines)
        // Very short pieces ("Dr.", "1.") are held and joined to what follows.
        if sentence.count >= 8 {
          sentences.append(sentence)
          start = next
        }
      }
      index = next
    }
    buffer = String(buffer[start...])
    return sentences
  }

  /// Returns whatever is left once the reply has ended.
  mutating func finish() -> String? {
    defer { buffer = "" }
    let rest = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
    return rest.isEmpty ? nil : rest
  }
}
