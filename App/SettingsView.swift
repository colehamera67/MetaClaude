import MWDATCore
import SwiftUI

struct SettingsView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var apiKey = ""
  @State private var ebayID = ""
  @State private var ebaySecret = ""

  var body: some View {
    @Bindable var model = model
    NavigationStack {
      Form {
        Section {
          if model.glasses.registration == .registered {
            LabeledContent("Status", value: model.glasses.isReady ? "Ready" : "Linked, but not in use")
            Button("Update glasses app") { model.glasses.updateGlassesApp() }
            Button("Disconnect", role: .destructive) { model.glasses.disconnect() }
          } else {
            Button("Connect glasses") { model.glasses.connect() }
              .disabled(model.glasses.registration == .registering)
          }
          if let error = model.glasses.errorMessage {
            Text(error).foregroundStyle(.red)
          }
        } header: {
          Text("Glasses")
        } footer: {
          Text("Connecting opens the Meta AI app. Developer Mode has to be on there.")
        }

        Section {
          if model.hasAPIKey {
            LabeledContent("Claude API key", value: "Saved")
            Button("Remove key", role: .destructive) { model.saveAPIKey("") }
          } else {
            SecureField("Claude API key", text: $apiKey)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
            Button("Save key") {
              model.saveAPIKey(apiKey)
              apiKey = ""
            }
            .disabled(apiKey.isEmpty)
          }
          Picker("Model", selection: $model.claudeModel) {
            ForEach(ClaudeModel.allCases) { option in
              Text(option.label).tag(option)
            }
          }
        } header: {
          Text("AI")
        } footer: {
          Text("The key stays in this iPhone's keychain. Snapshots are sent to Anthropic to be answered.")
        }

        Section {
          if model.hasEbayKeys {
            LabeledContent("eBay keys", value: "Saved")
            Button("Remove eBay keys", role: .destructive) { model.saveEbayKeys(clientID: "", clientSecret: "") }
          } else {
            TextField("App ID (Client ID)", text: $ebayID)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
            SecureField("Cert ID (Client Secret)", text: $ebaySecret)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
            Button("Save eBay keys") {
              model.saveEbayKeys(clientID: ebayID, clientSecret: ebaySecret)
              ebayID = ""
              ebaySecret = ""
            }
            .disabled(ebayID.isEmpty || ebaySecret.isEmpty)
          }
        } header: {
          Text("eBay (optional)")
        } footer: {
          Text("Lets Claude check what items are listed for on eBay right now. Use the Production keys from developer.ebay.com. Sold prices still come from web search.")
        }

        Section("Speaking speed") {
          Slider(value: $model.speechRate, in: 0.4...0.65) {
            Text("Speaking speed")
          } minimumValueLabel: {
            Image(systemName: "tortoise")
          } maximumValueLabel: {
            Image(systemName: "hare")
          }
        }
      }
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }
}
