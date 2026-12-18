import Foundation

/// A saved set of instructions telling the AI what to do with a snapshot.
struct AskTask: Codable, Identifiable, Equatable {
  var id = UUID()
  var name: String
  var instructions: String

  static let defaults = [
    AskTask(
      name: "What is this?",
      instructions: "Tell me what I'm looking at and the one or two most useful things to know about it."),
    AskTask(
      name: "Read it to me",
      instructions: "Read the main text in front of me out loud, word for word. Skip small print unless it matters."),
    AskTask(
      name: "Translate",
      instructions: "Translate any text you see into English. Just give me the translation."),
  ]
}

/// The user's tasks plus which one is active. Never empty.
struct TaskList: Codable, Equatable {
  private(set) var tasks: [AskTask]
  private(set) var selectedID: UUID

  init(tasks: [AskTask] = AskTask.defaults) {
    let usable = tasks.isEmpty ? AskTask.defaults : tasks
    self.tasks = usable
    self.selectedID = usable[0].id
  }

  var selected: AskTask { tasks.first { $0.id == selectedID } ?? tasks[0] }

  mutating func select(_ id: UUID) {
    if tasks.contains(where: { $0.id == id }) { selectedID = id }
  }

  mutating func add(_ task: AskTask) {
    tasks.append(task)
    selectedID = task.id
  }

  mutating func update(_ task: AskTask) {
    guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
    tasks[index] = task
  }

  /// The last remaining task can't be removed.
  mutating func remove(_ id: UUID) {
    guard tasks.count > 1 else { return }
    tasks.removeAll { $0.id == id }
    if !tasks.contains(where: { $0.id == selectedID }) { selectedID = tasks[0].id }
  }
}
