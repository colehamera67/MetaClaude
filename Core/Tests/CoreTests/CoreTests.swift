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

@Test func readsTextAndStop() throws {
  var reply = ReplyAccumulator()
  #expect(try reply.handle(line: "event: content_block_delta") == nil)
  #expect(try reply.handle(line: #"data: {"type":"ping"}"#) == nil)
  _ = try reply.handle(line: #"data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#)
  let thinking = #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"x"}}"#
  #expect(try reply.handle(line: thinking) == nil)
  _ = try reply.handle(line: #"data: {"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}"#)
  let text = #"data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Hi"}}"#
  #expect(try reply.handle(line: text) == .text("Hi"))
  _ = try reply.handle(line: #"data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}"#)
  #expect(reply.stopReason == "refusal")
  #expect(throws: ClaudeError(message: "Overloaded")) {
    try reply.handle(line: #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)
  }
}

/// A search that pauses has to be sent back block for block.
@Test func keepsPausedSearchForResume() throws {
  let lines = [
    #"data: {"type":"message_start","message":{"id":"m","container":{"id":"cont_1"}}}"#,
    #"data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#,
    #"data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"sig"}}"#,
    #"data: {"type":"content_block_stop","index":0}"#,
    #"data: {"type":"content_block_start","index":1,"content_block":{"type":"server_tool_use","id":"srv_1","name":"web_search","input":{}}}"#,
    #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"query\": \"mug"}}"#,
    #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":" ebay sold\"}"}}"#,
    #"data: {"type":"content_block_stop","index":1}"#,
    #"data: {"type":"content_block_start","index":2,"content_block":{"type":"web_search_tool_result","tool_use_id":"srv_1","content":[{"type":"web_search_result","url":"https://example.com","encrypted_content":"abc"}]}}"#,
    #"data: {"type":"content_block_stop","index":2}"#,
    #"data: {"type":"message_delta","delta":{"stop_reason":"pause_turn"}}"#,
  ]
  var reply = ReplyAccumulator()
  var updates: [ReplyAccumulator.Update] = []
  for line in lines { if let update = try reply.handle(line: line) { updates.append(update) } }
  #expect(updates == [.searching])
  #expect(reply.stopReason == "pause_turn")
  #expect(reply.containerID == "cont_1")
  #expect(reply.blocks.count == 3)
  #expect(reply.blocks[0]["signature"] as? String == "sig")
  #expect((reply.blocks[1]["input"] as? [String: Any])?["query"] as? String == "mug ebay sold")
  #expect(reply.blocks[2]["type"] as? String == "web_search_tool_result")

  let data = try ClaudeRequest.body(
    instructions: "Price this", jpeg: Data(), model: .opus,
    history: [["role": "assistant", "content": reply.blocks]], container: reply.containerID)
  let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
  let messages = try #require(json["messages"] as? [[String: Any]])
  #expect(messages.map { $0["role"] as? String } == ["user", "assistant"])
  #expect((messages[1]["content"] as? [[String: Any]])?.count == 3)
  #expect(json["container"] as? String == "cont_1")
}

@Test func collectsCitations() throws {
  var reply = ReplyAccumulator()
  _ = try reply.handle(line: #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":"","citations":[]}}"#)
  _ = try reply.handle(line: #"data: {"type":"content_block_delta","index":0,"delta":{"type":"citations_delta","citation":{"type":"web_search_result_location","url":"https://e.com"}}}"#)
  #expect((reply.blocks[0]["citations"] as? [Any])?.count == 1)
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
  let tools = try #require(json["tools"] as? [[String: Any]])
  #expect(tools.map { $0["type"] as? String } == ["web_search_20260318", "web_fetch_20260318"])
  #expect(json["container"] == nil)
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

@Test func ebayToolInputIsChecked() {
  #expect(EbayPrices.input(from: ["query": " Yeti mug "]) == EbayPrices.Input(query: "Yeti mug", condition: "any"))
  #expect(EbayPrices.input(from: ["query": "mug", "condition": "used"])?.condition == "used")
  #expect(EbayPrices.input(from: ["query": ""]) == nil)
  #expect(EbayPrices.input(from: ["query": "mug", "condition": "broken"]) == nil)
  #expect(EbayPrices.input(from: ["condition": "new"]) == nil)
  #expect(EbayPrices.input(from: nil) == nil)
}

@Test func ebaySearchURL() throws {
  let url = EbayPrices.searchURL(for: .init(query: "lego 75192 & more", condition: "new"))
  let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
  #expect(items.first { $0.name == "q" }?.value == "lego 75192 & more")
  #expect(items.first { $0.name == "filter" }?.value == "buyingOptions:{FIXED_PRICE},priceCurrency:USD,conditions:{NEW}")
  #expect(url.absoluteString.contains("%26"))
}

@Test func ebaySummary() throws {
  let response = #"""
    {"total": 412, "itemSummaries": [
      {"title": "A", "price": {"value": "10.00", "currency": "USD"}, "condition": "Used",
       "shippingOptions": [{"shippingCost": {"value": "5.00", "currency": "USD"}}]},
      {"title": "B", "price": {"value": "20.00", "currency": "USD"}, "condition": "New"},
      {"title": "C", "price": {"value": "30.00", "currency": "USD"}, "condition": "New"},
      {"title": "No price"}
    ]}
    """#
  let text = try EbayPrices.summary(from: Data(response.utf8))
  let json = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
  #expect(json["listings_found"] as? Int == 412)
  #expect(json["listings_priced"] as? Int == 3)
  let prices = try #require(json["asking_price_usd_with_shipping"] as? [String: Double])
  #expect(prices["lowest"] == 15)
  #expect(prices["median"] == 20)
  #expect(prices["p25"] == 17.5)
  #expect(prices["highest"] == 30)
  #expect((json["examples"] as? [Any])?.count == 3)

  let empty = try EbayPrices.summary(from: Data(#"{"total": 0}"#.utf8))
  #expect(empty.contains("No fixed-price listings"))
  #expect(throws: ClaudeError.self) { try EbayPrices.summary(from: Data("<html>".utf8)) }
}
