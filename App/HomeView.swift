import MWDATCore
import PhotosUI
import SwiftUI

struct HomeView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.scenePhase) private var scenePhase
  @FocusState private var editing: Bool
  @State private var showSettings = false
  @State private var testPhoto: PhotosPickerItem?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          taskEditor
          if let error = model.errorMessage ?? model.glasses.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle")
              .foregroundStyle(.red)
          }
          if let snapshot = model.snapshot {
            Image(uiImage: snapshot)
              .resizable()
              .scaledToFit()
              .clipShape(RoundedRectangle(cornerRadius: 12))
              .frame(maxWidth: .infinity, maxHeight: 260)
              .accessibilityLabel("Snapshot from your glasses")
          }
          if !model.reply.isEmpty {
            Text(model.reply)
              .font(.title3)
              .textSelection(.enabled)
          }
        }
        .padding()
      }
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle("Glasses Ask")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          PhotosPicker(selection: $testPhoto, matching: .images) {
            Label("Test with a photo", systemImage: "photo")
          }
          .disabled(model.phase != .idle)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Settings", systemImage: "gearshape") { showSettings = true }
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") { editing = false }
        }
      }
      .safeAreaInset(edge: .bottom) { askButton }
    }
    .sheet(isPresented: $showSettings) { SettingsView() }
    .onChange(of: testPhoto) { _, item in
      guard let item else { return }
      testPhoto = nil
      Task {
        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
          model.ask(photo: image)
        } else {
          model.errorMessage = "That photo couldn't be opened."
        }
      }
    }
    .onChange(of: scenePhase) { _, phase in
      // Frees the glasses when the app isn't in use. An ask in progress keeps going.
      if phase == .background, model.phase == .idle { model.glasses.endSession() }
    }
  }

  private var taskEditor: some View {
    let task = model.taskList.selected
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Menu {
          ForEach(model.taskList.tasks) { item in
            Button {
              model.taskList.select(item.id)
            } label: {
              if item.id == task.id {
                Label(item.name, systemImage: "checkmark")
              } else {
                Text(item.name)
              }
            }
          }
        } label: {
          Label("Switch task", systemImage: "chevron.up.chevron.down")
        }
        Spacer()
        Button("New task", systemImage: "plus") {
          model.taskList.add(AskTask(name: "New task", instructions: ""))
          editing = true
        }
        Button("Delete task", systemImage: "trash", role: .destructive) {
          model.taskList.remove(task.id)
        }
        .labelStyle(.iconOnly)
        .disabled(model.taskList.tasks.count == 1)
      }
      TextField("Task name", text: field(\.name))
        .font(.title2.bold())
        .focused($editing)
      TextField("Tell the AI what to do with each snapshot", text: field(\.instructions), axis: .vertical)
        .lineLimit(4...12)
        .focused($editing)
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
    .disabled(model.phase != .idle)
  }

  /// Edits save as you type.
  private func field(_ path: WritableKeyPath<AskTask, String>) -> Binding<String> {
    Binding(
      get: { model.taskList.selected[keyPath: path] },
      set: { value in
        var task = model.taskList.selected
        task[keyPath: path] = value
        model.taskList.update(task)
      })
  }

  private var askButton: some View {
    VStack(spacing: 8) {
      Text(status)
        .font(.footnote)
        .foregroundStyle(.secondary)
      Button {
        editing = false
        if model.phase == .idle { model.ask() } else { model.stop() }
      } label: {
        Text(model.phase == .idle ? "Ask" : "Stop")
          .font(.title.bold())
          .frame(maxWidth: .infinity, minHeight: 72)
      }
      .buttonStyle(.borderedProminent)
      .tint(model.phase == .idle ? Color.accentColor : Color.red)
    }
    .padding()
    .background(.bar)
  }

  private var status: String {
    switch model.phase {
    case .looking: return "Taking a snapshot"
    case .thinking: return "Thinking"
    case .searching: return "Searching the web"
    case .checkingEbay: return "Checking eBay"
    case .speaking: return "Speaking"
    case .idle:
      if !model.hasAPIKey { return "Add your Claude API key in Settings" }
      if model.glasses.registration != .registered { return "Connect your glasses in Settings" }
      return model.glasses.isReady ? "Glasses ready" : "Put your glasses on"
    }
  }
}
