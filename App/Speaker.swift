import AVFoundation

/// Speaks sentences in order. Audio goes to the glasses when they're the phone's Bluetooth output.
@MainActor
final class Speaker {
  private let synthesizer = AVSpeechSynthesizer()

  func say(_ text: String, rate: Float) {
    if !synthesizer.isSpeaking {
      let session = AVAudioSession.sharedInstance()
      try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
      try? session.setActive(true)
    }
    let utterance = AVSpeechUtterance(string: text)
    utterance.rate = rate
    synthesizer.speak(utterance)
  }

  func stop() {
    synthesizer.stopSpeaking(at: .immediate)
    release()
  }

  func waitUntilDone() async {
    // Speech can take a moment to begin after it's queued.
    try? await Task.sleep(for: .milliseconds(300))
    while synthesizer.isSpeaking, !Task.isCancelled {
      try? await Task.sleep(for: .milliseconds(100))
    }
    release()
  }

  /// Lets music or podcasts return to full volume.
  private func release() {
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
}
