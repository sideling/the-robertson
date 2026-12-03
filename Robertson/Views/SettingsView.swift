import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context

    @State private var clientID = Keychain.get(SecretKey.ouraClientID) ?? ""
    @State private var clientSecret = Keychain.get(SecretKey.ouraClientSecret) ?? ""
    @State private var anthropicKey = Keychain.get(SecretKey.anthropicAPIKey) ?? ""
    @State private var connected = OuraAuth.shared.isConnected
    @State private var status: String?
    @AppStorage(AlertService.enabledKey) private var alertsEnabled = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Client ID", text: $clientID)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Client secret", text: $clientSecret)
                    LabeledContent("Redirect URI") {
                        Text(OuraAuth.redirectURI).font(.caption.monospaced()).textSelection(.enabled)
                    }
                } header: {
                    Text("Oura app credentials")
                } footer: {
                    Text("From cloud.ouraring.com → OAuth applications. Add the redirect URI above to your Oura app exactly as shown. Stored only in this phone's Keychain.")
                }

                Section("Oura account") {
                    LabeledContent("Status", value: connected ? "Connected" : "Not connected")
                    if connected {
                        Button("Sync now") { Task { await syncNow() } }
                        Button("Disconnect", role: .destructive) {
                            OuraAuth.shared.signOut()
                            connected = false
                        }
                    } else {
                        Button("Connect Oura") { Task { await connect() } }
                            .disabled(clientID.isEmpty || clientSecret.isEmpty)
                    }
                    if let last = SyncService.lastSync {
                        LabeledContent("Last sync", value: last.formatted(.relative(presentation: .named)))
                    }
                }

                Section {
                    Toggle("Recovery alerts", isOn: $alertsEnabled)
                        .onChange(of: alertsEnabled) { _, on in
                            if on { Task { alertsEnabled = await AlertService.requestPermission() } }
                        }
                } footer: {
                    Text("Notifies you about low readiness, raised resting heart rate, low HRV, raised temperature or poor sleep. Checked when iOS runs a background refresh and whenever you open the app.")
                }

                Section {
                    SecureField("Anthropic API key", text: $anthropicKey)
                } header: {
                    Text("AI coach")
                } footer: {
                    Text("Create a key at platform.claude.com → API keys. Usage is billed to your Anthropic account. Stored only in this phone's Keychain.")
                }

                if let status {
                    Section { Text(status).font(.footnote) }
                }
            }
            .navigationTitle("Settings")
            .onChange(of: clientID) { _, v in Keychain.set(v.trimmingCharacters(in: .whitespaces), for: SecretKey.ouraClientID) }
            .onChange(of: clientSecret) { _, v in Keychain.set(v.trimmingCharacters(in: .whitespaces), for: SecretKey.ouraClientSecret) }
            .onChange(of: anthropicKey) { _, v in Keychain.set(v.trimmingCharacters(in: .whitespaces), for: SecretKey.anthropicAPIKey) }
        }
    }

    private func connect() async {
        do {
            try await OuraAuth.shared.signIn()
            connected = true
            status = "Connected. Syncing your history (the first sync pulls a year of data)…"
            await syncNow()
        } catch {
            status = error.localizedDescription
        }
    }

    private func syncNow() async {
        do {
            try await SyncService(context: context).sync()
            try AlertService.evaluate(context: context)
            status = "Synced."
        } catch {
            status = error.localizedDescription
        }
    }
}
