import SwiftUI
import LocalAuthentication

struct SettingsView: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage("qualityWifi") private var qualityWifi = "Auto"
    @AppStorage("qualityMobile") private var qualityMobile = "480p"
    @AppStorage("autoplayNext") private var autoplayNext = false
    @AppStorage("skipSeconds") private var skipSeconds = 10
    @AppStorage("downloadWifiOnly") private var downloadWifiOnly = true
    @AppStorage("downloadQuality") private var downloadQuality = "720p"
    @AppStorage("faceIDLock") private var faceIDLock = true
    @AppStorage("hideInSwitcher") private var hideInSwitcher = true
    @AppStorage("privateMode") private var privateMode = false
    @AppStorage("darkMode") private var darkMode = false
    @ObservedObject private var store = Store.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @State private var confirmDownloads = false
    @State private var confirmHistory = false

    var body: some View {
        PageShell {
            PageTitle(title: "Settings")

            GroupHeader(title: "Sources")
            group {
                ForEach(SourceID.allCases, id: \.self) { src in
                    SourceToggle(src: src)
                    if src != SourceID.allCases.last { divider }
                }
            }

            GroupHeader(title: "Playback")
            group {
                pickerRow("Quality on Wi-Fi", selection: $qualityWifi,
                          options: ["Auto", "1080p", "720p", "480p"])
                divider
                pickerRow("Quality on mobile data", selection: $qualityMobile,
                          options: ["480p", "Auto", "720p"])
                divider
                toggleRow("Autoplay next video", isOn: $autoplayNext)
                divider
                HStack {
                    Text("Double-tap skip").foregroundStyle(T.text(scheme == .dark))
                    Spacer()
                    Picker("", selection: $skipSeconds) {
                        Text("10 s").tag(10)
                        Text("15 s").tag(15)
                        Text("30 s").tag(30)
                    }
                    .pickerStyle(.menu).tint(Color(red: 0.659, green: 0.286, blue: 0))
                }
                .padding(.horizontal, 14).frame(minHeight: 48)
            }
            note("Playback quality follows the current connection where a source provides multiple versions. Lower mobile quality can reduce data use.")
            HStack(spacing: 8) {
                Circle().fill(network.isConnected ? Color.green : T.danger).frame(width: 8, height: 8)
                Text(network.isOnWiFi ? "Connected via Wi-Fi" : (network.isOnCellular ? "Connected via mobile data" : (network.isConnected ? "Connected" : "No connection")))
                    .font(.caption).foregroundStyle(T.gray)
            }
            .padding(.horizontal, 4)

            GroupHeader(title: "Downloads")
            group {
                toggleRow("Download on Wi-Fi only", isOn: $downloadWifiOnly)
                divider
                pickerRow("Download quality", selection: $downloadQuality,
                          options: ["720p", "1080p", "480p"])
                divider
                note("Download quality is used when the source provides multiple MP4 versions. HLS-only streams cannot currently be saved as files.")
                actionRow(confirmDownloads ? "Tap again to confirm" : "Delete all downloads") {
                    if confirmDownloads {
                        store.deleteDownloads(); confirmDownloads = false
                    } else {
                        confirmDownloads = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                            confirmDownloads = false
                        }
                    }
                }
            }

            GroupHeader(title: "Privacy")
            group {
                toggleRow("Require device authentication", isOn: $faceIDLock)
                divider
                toggleRow("Hide screen in app switcher", isOn: $hideInSwitcher)
                divider
                toggleRow("Private mode", isOn: $privateMode)
                divider
                actionRow(confirmHistory ? "Tap again to confirm" : "Clear watch history") {
                    if confirmHistory {
                        store.clearHistory(); confirmHistory = false
                    } else {
                        confirmHistory = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                            confirmHistory = false
                        }
                    }
                }
            }
            note("Private mode stops new items being added to watch history. Device authentication may use Face ID, Touch ID, or your device passcode.")

            GroupHeader(title: "Appearance")
            group {
                toggleRow("Dark mode", isOn: $darkMode)
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(T.separator(scheme == .dark)).frame(height: 1)
            .padding(.leading, 14)
    }

    @ViewBuilder
    private func group<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background(T.card(scheme == .dark), in: RoundedRectangle(cornerRadius: 18))
            .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title).foregroundStyle(T.text(scheme == .dark))
            Spacer()
            Toggle(title, isOn: isOn).labelsHidden().tint(T.orange)
                .accessibilityLabel(title)
        }
        .padding(.horizontal, 14).frame(minHeight: 48)
    }

    private func pickerRow(_ title: String, selection: Binding<String>,
                           options: [String]) -> some View {
        HStack {
            Text(title).foregroundStyle(T.text(scheme == .dark))
            Spacer()
            Picker(title, selection: selection) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            .tint(Color(red: 0.659, green: 0.286, blue: 0))
            .accessibilityLabel(title)
        }
        .padding(.horizontal, 14).frame(minHeight: 48)
    }

    private func actionRow(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(T.danger)
                Spacer()
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(title)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(T.gray)
            .padding(.horizontal, 4)
    }
}

struct SourceToggle: View {
    let src: SourceID
    @Environment(\.colorScheme) private var scheme
    @State private var on: Bool

    init(src: SourceID) {
        self.src = src
        _on = State(initialValue: src.isEnabled)
    }

    var body: some View {
        HStack {
            Text(src.label).foregroundStyle(T.text(scheme == .dark))
            Spacer()
            Toggle("Enable \(src.label)", isOn: $on).labelsHidden().tint(T.orange)
                .accessibilityLabel("Enable \(src.label)")
                .onChange(of: on) { _, value in
                    UserDefaults.standard.set(value, forKey: src.enabledKey)
                }
        }
        .padding(.horizontal, 14).frame(minHeight: 48)
    }
}

// App lock accepts the system's available device authentication method.
struct LockGate: View {
    @AppStorage("faceIDLock") private var faceIDLock = true
    @State private var unlocked = false
    @State private var failed = false
    @State private var authenticating = false
    @AppStorage("darkMode") private var darkMode = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if !faceIDLock || unlocked {
                RootView()
            } else {
                ZStack {
                    T.bg(darkMode).ignoresSafeArea()
                    VStack(spacing: 16) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 56)).foregroundStyle(T.orange)
                        Text(failed ? "Authentication failed" : "App locked")
                            .foregroundStyle(T.text(darkMode))
                            .font(.headline)
                        Chip(title: "Unlock", selected: true) { authenticate() }
                    }
                }
                .task { if scenePhase == .active { authenticate() } }
            }
        }
        .preferredColorScheme(darkMode ? .dark : .light)
        .onChange(of: faceIDLock) { _, enabled in
            if enabled {
                unlocked = false
                authenticate()
            } else {
                unlocked = true
                failed = false
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                if faceIDLock { unlocked = false }
            } else if faceIDLock && !unlocked {
                authenticate()
            }
        }
    }

    private func authenticate() {
        guard !authenticating else { return }
        authenticating = true
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // Without a configured device passcode, do not permanently lock the app out.
            unlocked = true
            failed = false
            authenticating = false
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication,
                               localizedReason: "Unlock SEVEN") { success, _ in
            DispatchQueue.main.async {
                let canUnlock = success && scenePhase == .active
                unlocked = canUnlock
                failed = !success
                authenticating = false
            }
        }
    }
}
