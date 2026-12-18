import MWDATCamera
import MWDATCore
import Observation
import UIKit

struct GlassesError: LocalizedError {
  let message: String
  var errorDescription: String? { message }
}

/// Connects to the glasses through Meta's SDK and takes single snapshots.
@Observable
@MainActor
final class GlassesCamera {
  private(set) var registration: RegistrationState = .unavailable
  /// Whether glasses are connected and usable right now.
  private(set) var isReady = false
  var errorMessage: String?

  @ObservationIgnored private let wearables: any WearablesInterface
  @ObservationIgnored private let selector: AutoDeviceSelector
  @ObservationIgnored private var session: DeviceSession?
  @ObservationIgnored private var lastStream: MWDATCamera.Stream?

  init() {
    let wearables = Wearables.shared
    let selector = AutoDeviceSelector(wearables: wearables)
    self.wearables = wearables
    self.selector = selector
    registration = wearables.registrationState
    Task { [weak self] in
      for await state in wearables.registrationStateStream() { self?.registration = state }
    }
    Task { [weak self] in
      for await device in selector.activeDeviceStream() { self?.isReady = device != nil }
    }
  }

  // MARK: Linking with the Meta AI app

  func connect() {
    errorMessage = nil
    Task {
      do { try await wearables.startRegistration() } catch { errorMessage = error.localizedDescription }
    }
  }

  func disconnect() {
    endSession()
    Task {
      do { try await wearables.startUnregistration() } catch { errorMessage = error.localizedDescription }
    }
  }

  func updateGlassesApp() {
    Task {
      do { try await wearables.openDATGlassesAppUpdate() } catch { errorMessage = error.localizedDescription }
    }
  }

  /// Meta AI returns to this app through a link after linking or a permission prompt.
  func handle(url: URL) {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    guard items?.contains(where: { $0.name == "metaWearablesAction" }) == true else { return }
    Task {
      do { _ = try await wearables.handleUrl(url) } catch { errorMessage = error.localizedDescription }
    }
  }

  // MARK: Snapshots

  func takeSnapshot() async throws -> UIImage {
    guard registration == .registered else {
      throw GlassesError(message: "Connect your glasses in Settings first.")
    }
    let session = try await startedSession()
    if try await wearables.checkPermissionStatus(.camera) != .granted {
      // Switches to the Meta AI app and comes back.
      guard try await wearables.requestPermission(.camera) == .granted else {
        throw GlassesError(message: "Allow camera access in the Meta AI app to take snapshots.")
      }
    }
    return try await capture(on: session)
  }

  /// Ends the link to the glasses. The next snapshot starts a new one.
  func endSession() {
    session?.stop()
    session = nil
  }

  /// Reuses the open session when there is one, since starting one takes a while.
  private func startedSession() async throws -> DeviceSession {
    if let current = session {
      if current.state == .started { return current }
      endSession()
      _ = try await wait(seconds: 5) { current.state == .stopped }
    }

    let new = try wearables.createSession(deviceSelector: selector)
    session = new
    let problem = Latest<DeviceSessionError>()
    let token = new.errorPublisher.listen { error in problem.value = error }
    defer { Task { await token.cancel() } }

    do {
      try new.start()
      let started = try await wait(seconds: 20) {
        if let error = problem.value { throw error }
        return new.state == .started
      }
      guard started else {
        throw GlassesError(message: "The glasses didn't respond. Put them on, then try again.")
      }
      return new
    } catch {
      endSession()
      throw Self.friendly(error)
    }
  }

  private func capture(on session: DeviceSession) async throws -> UIImage {
    // The previous camera has to finish closing before a new one can open.
    if let previous = lastStream { _ = try await wait(seconds: 5) { previous.state == .stopped } }

    let config = StreamConfiguration(videoCodec: .raw, resolution: .high, frameRate: 15)
    guard let camera = try session.addCamera(config: config) else {
      throw GlassesError(message: "The camera couldn't start. Try again.")
    }
    let stream = camera.stream
    lastStream = stream

    let frame = Latest<UIImage>()
    let photo = Latest<Data>()
    let failure = Latest<StreamError>()
    let photoFailed = Latest<Bool>()
    let tokens: [any AnyListenerToken] = [
      stream.videoFramePublisher.listen { newFrame in
        guard let image = newFrame.makeUIImage() else { return }
        frame.value = image
      },
      stream.photoDataPublisher.listen { newPhoto in photo.value = newPhoto.data },
      stream.errorPublisher.listen { error in
        if error == .photoCaptureFailed {
          photoFailed.value = true
        } else {
          failure.value = error
        }
      },
    ]
    defer {
      camera.stop()
      Task { for token in tokens { await token.cancel() } }
    }
    stream.start()

    let hasFrame = try await wait(seconds: 20) {
      if let error = failure.value { throw error }
      return stream.state == .streaming && frame.value != nil
    }
    guard hasFrame else {
      throw GlassesError(message: "No picture came from the glasses. Make sure they're unfolded and on your face.")
    }

    // A still photo is sharper than a video frame. If it doesn't arrive, the latest frame still works.
    if stream.capturePhoto(format: .jpeg) {
      _ = try await wait(seconds: 8) {
        photo.value != nil || photoFailed.value == true || failure.value != nil
      }
    }
    if let data = photo.value, let image = UIImage(data: data) { return image }
    if let image = frame.value { return image }
    throw GlassesError(message: "The snapshot didn't come through. Try again.")
  }

  /// Checks `condition` until it's true. Returns false if time runs out.
  private func wait(seconds: Double, until condition: () throws -> Bool) async throws -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
      if try condition() { return true }
      try await Task.sleep(for: .milliseconds(50))
    }
    return try condition()
  }

  private static func friendly(_ error: any Error) -> any Error {
    guard let sessionError = error as? DeviceSessionError else { return error }
    switch sessionError {
    case .deviceNotWorn:
      return GlassesError(message: "Put your glasses on, then ask again.")
    case .noEligibleDevice:
      return GlassesError(message: "No glasses found. Put them on, and check Developer Mode is on in the Meta AI app.")
    case .datAppOnTheGlassesUpdateRequired:
      return GlassesError(message: "Your glasses need an update. Tap Update glasses app in Settings.")
    default:
      return error
    }
  }
}

/// Holds the newest value sent by an SDK callback, which can arrive on any thread.
final class Latest<Value>: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: Value?

  var value: Value? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return stored
    }
    set {
      lock.lock()
      defer { lock.unlock() }
      stored = newValue
    }
  }
}
