import Observation
import UIKit

/// Runs one ask from start to finish: snapshot, Claude, speech.
@Observable
@MainActor
final class AppModel {
  enum Phase { case idle, looking, thinking, searching, speaking }

  let glasses = GlassesCamera()
  private(set) var phase = Phase.idle
  private(set) var reply = ""
  private(set) var snapshot: UIImage?
  var errorMessage: String?

  var taskList: TaskList {
    didSet { UserDefaults.standard.set(try? JSONEncoder().encode(taskList), forKey: "taskList") }
  }
  var claudeModel: ClaudeModel {
    didSet { UserDefaults.standard.set(claudeModel.rawValue, forKey: "model") }
  }
  var speechRate: Double {
    didSet { UserDefaults.standard.set(speechRate, forKey: "speechRate") }
  }
  private(set) var hasAPIKey = Keychain.apiKey != nil

  @ObservationIgnored private let speaker = Speaker()
  @ObservationIgnored private var running: Task<Void, Never>?

  init(setupError: String?) {
    let defaults = UserDefaults.standard
    let savedTasks = defaults.data(forKey: "taskList").flatMap { try? JSONDecoder().decode(TaskList.self, from: $0) }
    let savedModel = defaults.string(forKey: "model").flatMap { ClaudeModel(rawValue: $0) }
    taskList = savedTasks ?? TaskList()
    claudeModel = savedModel ?? .opus
    speechRate = defaults.object(forKey: "speechRate") as? Double ?? 0.5
    errorMessage = setupError
  }

  func saveAPIKey(_ key: String) {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    if !Keychain.setAPIKey(trimmed.isEmpty ? nil : trimmed) {
      errorMessage = "The key couldn't be saved on this phone."
    }
    hasAPIKey = Keychain.apiKey != nil
  }

  /// Asks about what the glasses see, or about `photo` when testing without them.
  func ask(photo: UIImage? = nil) {
    guard phase == .idle else { return }
    guard let apiKey = Keychain.apiKey else {
      errorMessage = "Add your Claude API key in Settings first."
      return
    }
    let instructions = taskList.selected.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !instructions.isEmpty else {
      errorMessage = "Write some instructions for this task first."
      return
    }
    reply = ""
    snapshot = nil
    errorMessage = nil
    glasses.errorMessage = nil
    phase = .looking

    running = Task {
      do {
        let image: UIImage
        if let photo {
          image = photo
        } else {
          image = try await glasses.takeSnapshot()
        }
        snapshot = image
        phase = .thinking
        try await answer(instructions: instructions, image: image, apiKey: apiKey)
        await speaker.waitUntilDone()
      } catch {
        speaker.stop()
        if !Task.isCancelled { errorMessage = error.localizedDescription }
      }
      phase = .idle
    }
  }

  func stop() {
    running?.cancel()
    speaker.stop()
  }

  private func answer(instructions: String, image: UIImage, apiKey: String) async throws {
    guard let jpeg = image.jpegForUpload() else { throw ClaudeError(message: "The snapshot couldn't be read.") }
    var chunker = SentenceChunker()
    var paused: [[[String: Any]]] = []
    var container: String?

    // A reply that searches the web can pause partway. Each pause is sent back so Claude carries on.
    for _ in 0..<5 {
      var request = URLRequest(url: ClaudeRequest.endpoint, timeoutInterval: 120)
      request.httpMethod = "POST"
      request.allHTTPHeaderFields = ClaudeRequest.headers(apiKey: apiKey, model: claudeModel)
      request.httpBody = try ClaudeRequest.body(
        instructions: instructions, jpeg: jpeg, model: claudeModel, paused: paused, container: container)

      let (bytes, response) = try await URLSession.shared.bytes(for: request)
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      guard status == 200 else {
        var body = Data()
        for try await byte in bytes { body.append(byte) }
        throw ClaudeRequest.error(status: status, body: body)
      }

      var reply = ReplyAccumulator()
      for try await line in bytes.lines {
        switch try reply.handle(line: line) {
        case .text(let text):
          self.reply += text
          for sentence in chunker.add(text) { say(sentence) }
        case .searching:
          if phase == .thinking { phase = .searching }
        case nil:
          break
        }
      }
      try Task.checkCancellation()
      container = reply.containerID ?? container

      switch reply.stopReason {
      case "pause_turn":
        paused.append(reply.blocks)
        continue
      case "refusal":
        throw ClaudeError(message: "Claude declined this request.")
      case nil:
        throw ClaudeError(message: "The connection dropped before the answer finished.")
      default:
        if let rest = chunker.finish() { say(rest) }
        if self.reply.isEmpty { throw ClaudeError(message: "Claude sent an empty answer. Try again.") }
        return
      }
    }
    throw ClaudeError(message: "The search took too long. Try again.")
  }

  private func say(_ sentence: String) {
    guard !Task.isCancelled else { return }
    phase = .speaking
    speaker.say(sentence, rate: Float(speechRate))
  }
}

extension UIImage {
  /// Upright JPEG with the long edge capped, which keeps uploads quick.
  func jpegForUpload(maxEdge: CGFloat = 1568) -> Data? {
    let longEdge = max(size.width, size.height)
    guard longEdge > 0 else { return nil }
    let ratio = min(1, maxEdge / longEdge)
    let target = CGSize(width: size.width * ratio, height: size.height * ratio)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: target, format: format).jpegData(withCompressionQuality: 0.85) { _ in
      draw(in: CGRect(origin: .zero, size: target))
    }
  }
}
