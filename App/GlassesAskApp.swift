import MWDATCore
import SwiftUI

@main
struct GlassesAskApp: App {
  @State private var model: AppModel

  init() {
    var setupError: String?
    do {
      try Wearables.configure()
    } catch {
      setupError = "The glasses SDK failed to start: \(error.localizedDescription)"
    }
    _model = State(initialValue: AppModel(setupError: setupError))
  }

  var body: some Scene {
    WindowGroup {
      HomeView()
        .environment(model)
        .onOpenURL { url in model.glasses.handle(url: url) }
    }
  }
}
