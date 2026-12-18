import Foundation
import Testing

@testable import Core

@Test func chunkerStreamsSentences() {
  var chunker = SentenceChunker()
  #expect(chunker.add("This costs $4") == [])
  #expect(chunker.add(".50 today. It") == ["This costs $4.50 today."])
  #expect(chunker.add(" is a mug.") == [])
  #expect(chunker.finish() == "It is a mug.")
  #expect(chunker.finish() == nil)
}

@Test func chunkerHoldsShortPieces() {
  var chunker = SentenceChunker()
  #expect(chunker.add("Dr. Smith is here. ") == ["Dr. Smith is here."])
}

@Test func chunkerLosesNothing() {
  let text = "One sentence here. Another one! A third? Line\nbreak and the tail"
  var chunker = SentenceChunker()
  var out: [String] = []
  for character in text { out += chunker.add(String(character)) }
  if let rest = chunker.finish() { out.append(rest) }
  #expect(out.joined().filter { !$0.isWhitespace } == text.filter { !$0.isWhitespace })
}

@Test func parsesStream() throws {
  #expect(try StreamEvent.parse(line: "event: content_block_delta") == nil)
  #expect(try StreamEvent.parse(line: #"data: {"type":"ping"}"#) == nil)
  let text = #"data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Hi"}}"#
  #expect(try StreamEvent.parse(line: text) == .text("Hi"))
  let thinking = #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"x"}}"#
  #expect(try StreamEvent.parse(line: thinking) == nil)
  let stop = #"data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}"#
  #expect(try StreamEvent.parse(line: stop) == .stopped(reason: "refusal"))
  #expect(throws: ClaudeError(message: "Overloaded")) {
    try StreamEvent.parse(line: #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)
  }
}

@Test func buildsRequest() throws {
  let data = try ClaudeRequest.body(instructions: "Count the dogs", jpeg: Data([1, 2, 3]), model: .opus)
  let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
  #expect(json["model"] as? String == "claude-opus-5-5")
  #expect(json["stream"] as? Bool == true)
  #expect(json["fallbacks"] as? String == "default")
  let messages = try #require(json["messages"] as? [[String: Any]])
  let content = try #require(messages[0]["content"] as? [[String: Any]])
  #expect((content[0]["source"] as? [String: Any])?["data"] as? String == "AQID")
  #expect(content[1]["text"] as? String == "Task: Count the dogs")
}

@Test func haikuHasNoFallback() throws {
  let data = try ClaudeRequest.body(instructions: "x", jpeg: Data(), model: .haiku)
  let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
  #expect(json["fallbacks"] == nil)
  #expect(ClaudeRequest.headers(apiKey: "k", model: .haiku)["anthropic-beta"] == nil)
}

@Test func errorsAreReadable() {
  let body = Data(#"{"type":"error","error":{"type":"x","message":"credit balance is too low"}}"#.utf8)
  #expect(ClaudeRequest.error(status: 400, body: body).message == "credit balance is too low")
  #expect(ClaudeRequest.error(status: 401, body: body).message.contains("API key"))
}

@Test func taskListEditing() throws {
  var list = TaskList()
  let custom = AskTask(name: "Plants", instructions: "Name this plant")
  list.add(custom)
  #expect(list.selected == custom)
  var edited = custom
  edited.instructions = "Name this plant and say how to water it"
  list.update(edited)
  #expect(list.selected.instructions.contains("water"))
  let copy = try JSONDecoder().decode(TaskList.self, from: JSONEncoder().encode(list))
  #expect(copy == list)
  list.remove(custom.id)
  #expect(list.selected == list.tasks[0])
  for task in list.tasks { list.remove(task.id) }
  #expect(list.tasks.count == 1)
}
