import SwiftUI

/// Input preferences stored in UserDefaults for trackpad, mouse, and Accessibility.
enum InputSettings {
    static let pointerKey = "iDesk.pointerSpeed"
    static let scrollKey = "iDesk.scrollSpeed"
    static let naturalScrollingKey = "iDesk.naturalScrolling"
    static let defaultPointer = 1.6
    static let defaultScroll = 3.4

    static var pointerSpeed: CGFloat {
        CGFloat(UserDefaults.standard.object(forKey: pointerKey) as? Double ?? defaultPointer)
    }
    static var scrollSpeed: CGFloat {
        CGFloat(UserDefaults.standard.object(forKey: scrollKey) as? Double ?? defaultScroll)
    }

    /// True = content follows fingers/wheel (Mac/iPhone default); false = traditional.
    static var naturalScrolling: Bool {
        get { UserDefaults.standard.object(forKey: naturalScrollingKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: naturalScrollingKey) }
    }

    /// Keep the mouse mode button visible even when no pointer or AssistiveTouch is active.
    static let alwaysShowMouseModeKey = "iDesk.alwaysShowMouseMode"
    static var alwaysShowMouseMode: Bool {
        get { UserDefaults.standard.bool(forKey: alwaysShowMouseModeKey) }
        set { UserDefaults.standard.set(newValue, forKey: alwaysShowMouseModeKey) }
    }

    /// Auto-open the iPhone keyboard when tapping text fields on the desktop (without a hardware keyboard).
    static let autoKeyboardKey = "iDesk.autoKeyboard"
    static var autoKeyboard: Bool {
        get { UserDefaults.standard.object(forKey: autoKeyboardKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoKeyboardKey) }
    }

    /// Multiplies every scroll: 1 for natural scrolling, -1 for traditional.
    static var scrollDirection: CGFloat { naturalScrolling ? 1 : -1 }
}

/// iPhone-only settings sheet (when an external display is connected, desktop settings open there).
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(InputSettings.pointerKey) private var pointerSpeed = InputSettings.defaultPointer
    @AppStorage(InputSettings.scrollKey) private var scrollSpeed = InputSettings.defaultScroll
    @AppStorage(InputSettings.naturalScrollingKey) private var naturalScrolling = true
    @AppStorage(InputSettings.alwaysShowMouseModeKey) private var alwaysShowMouseMode = false
    @AppStorage(InputSettings.autoKeyboardKey) private var autoKeyboard = true
    @State private var displayMode = ExternalDisplay.resolution.map { ExternalDisplay.name(of: $0) } ?? "auto"
    @State private var refreshRate = ExternalDisplay.preferredRefreshRate
    @State private var fitsOverscan = ExternalDisplay.fitsOverscan
    @State private var uiScale = ExternalDisplay.uiScale
    @State private var ownProcess = DesktopModel.appsInOwnProcess

    /// What the connected display offers, plus the usual TV/monitor modes for choosing ahead of time.
    private var displayModes: [String] {
        var names = ExternalDisplay.resolutions.map { ExternalDisplay.name(of: $0) }
        for s in ["1920x1080", "1366x768", "1280x720"] where !names.contains(s) { names.append(s) }
        return names
    }
    @State private var showMouseCheck = false
    @ObservedObject private var updates = UpdateChecker.shared
    @ObservedObject private var remote = RemoteDisplay.shared
    @State private var showCheck = false
    @State private var showWelcome = false
    @State private var copiedDiagnostics = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    labeled("Pointer", systemImage: "cursorarrow.motionlines") {
                        Slider(value: $pointerSpeed, in: 0.6...4)
                    }
                    labeled("Scrolling", systemImage: "arrow.up.and.down") {
                        Slider(value: $scrollSpeed, in: 0.8...5)
                    }
                    Picker(selection: $naturalScrolling) {
                        Text("Natural (Mac)").tag(true)
                        Text("Traditional").tag(false)
                    } label: {
                        Label("Scroll direction", systemImage: "arrow.up.arrow.down")
                    }
                    Button("Reset to defaults") {
                        pointerSpeed = InputSettings.defaultPointer
                        scrollSpeed = InputSettings.defaultScroll
                    }
                } header: {
                    Text("Trackpad speed")
                }

                Section {
                    Picker(selection: $displayMode) {
                        Text("Automatic (sharp)").tag("auto")
                        ForEach(displayModes, id: \.self) { Text($0).tag($0) }
                    } label: {
                        Label("Display resolution", systemImage: "rectangle.expand.vertical")
                    }
                    Picker(selection: $refreshRate) {
                        Text("Automatic").tag(0)
                        ForEach(ExternalDisplay.refreshRates, id: \.self) { Text(verbatim: "\($0) Hz").tag($0) }
                    } label: {
                        Label("Refresh rate", systemImage: "gauge.with.dots.needle.67percent")
                    }
                    Picker(selection: $uiScale) {
                        ForEach(ExternalDisplay.scales, id: \.self) { Text(verbatim: "\(Int(($0 * 100).rounded())) %").tag($0) }
                    } label: {
                        Label("Scaling", systemImage: "plus.magnifyingglass")
                    }
                    Toggle(isOn: $fitsOverscan) {
                        Label("Fit a TV's visible area (overscan)", systemImage: "tv")
                    }
                } header: {
                    Text("External display")
                } footer: {
                    Text("A lower resolution makes everything on a 4K screen bigger and stays sharp; overscan fitting is only for TVs that cut the edges off.")
                }
                .onChange(of: displayMode) { _, tag in
                    guard tag != "auto" else { ExternalDisplay.resolution = nil; return }
                    if let size = ExternalDisplay.parseResolution(tag) { ExternalDisplay.resolution = size }
                }
                .onChange(of: refreshRate) { _, v in ExternalDisplay.preferredRefreshRate = v }
                .onChange(of: fitsOverscan) { _, v in ExternalDisplay.fitsOverscan = v }
                .onChange(of: uiScale) { _, v in ExternalDisplay.uiScale = v }

                Section {
                    Toggle(isOn: $autoKeyboard) {
                        Label("Auto-open keyboard on text fields", systemImage: "keyboard")
                    }
                    Toggle(isOn: $alwaysShowMouseMode) {
                        Label("Always show the mouse mode button", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    Button { showMouseCheck = true } label: {
                        Label("Mouse check", systemImage: "computermouse")
                    }
                } header: {
                    Text("Accessibility")
                }

                Section {
                    Toggle(isOn: $ownProcess) {
                        Label("iOS apps in their own process", systemImage: "square.stack.3d.up")
                    }
                    .disabled(!GuestProcess.isAvailable)
                } header: {
                    Text("Test")
                } footer: {
                    Text(GuestProcess.isAvailable
                         ? "A crashing app no longer closes iDesk, and closing its window quits it. Apps start without their saved data."
                         : "Needs iOS 18 or later, and extensions kept when signing iDesk.")
                }
                .onChange(of: ownProcess) { _, v in DesktopModel.appsInOwnProcess = v }

                Section {
                    HStack {
                        Label("Protocol", systemImage: "wave.3.right")
                        Spacer()
                        Text(remote.isOn ? "Continuity v1 Active" : "Idle")
                            .foregroundStyle(remote.isOn ? .green : .secondary)
                    }
                    if remote.isOn {
                        if let addr = remote.address {
                            LabeledContent("LAN Address", value: addr)
                        }
                        if !remote.pairingPin.isEmpty {
                            LabeledContent("Session PIN", value: remote.pairingPin)
                        }
                    }
                    Button {
                        dismiss()
                        LaptopModeController.present()
                    } label: {
                        Label(remote.isOn ? "Open Laptop Mode & Continuity" : "Start Laptop Mode & Continuity",
                              systemImage: "laptopcomputer.and.iphone")
                    }
                } header: {
                    Text("Kryvanta Continuity")
                } footer: {
                    Text("Lets Mirrovex and browsers drop files into Downloads, sync clipboard, and stream the desktop over Wi-Fi.")
                }

                Section("Help") {
                    Button { showWelcome = true } label: {
                        Label("Show the welcome guide", systemImage: "questionmark.circle")
                    }
                    Button { showCheck = true } label: {
                        Label("Check setup", systemImage: "checklist")
                    }
                    Button {
                        UIPasteboard.general.string = diagnosticsReport
                        copiedDiagnostics = true
                    } label: {
                        Label(copiedDiagnostics ? "Diagnostics copied" : "Copy diagnostics",
                              systemImage: "doc.on.doc")
                    }
                    Button {
                        if let url = Device.newIssue(
                            title: "[Bug] iDesk \(UpdateChecker.current)",
                            label: "bug",
                            body: "**iDesk:** \(UpdateChecker.current)\n**Device:** \(Device.summary)\n**Description:**\n\n\n```text\n\(diagnosticsReport)\n```"
                        ) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("Report a bug on GitHub", systemImage: "ladybug")
                    }
                }

                Section {
                    if let r = updates.available {
                        Button { updates.download() } label: {
                            Label(updates.stepText ?? String(localized: "Update to \(r.version)"), systemImage: "arrow.down.circle.fill")
                        }
                        .disabled(updates.step != nil)
                    } else {
                        Button { updates.check(userAsked: true) } label: {
                            Label(updates.checking ? String(localized: "Checking…") : String(localized: "Check for updates"),
                                  systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(updates.checking)
                    }
                } header: {
                    Text(verbatim: "iDesk \(UpdateChecker.current)")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let result = updates.lastResult, updates.available == nil { Text(verbatim: result) }
                        Text(verbatim: "iDesk \(UpdateChecker.current) - Kryvanta")
                    }
                }
            }
            .sheet(isPresented: $showMouseCheck) { MouseCheckView() }
            .sheet(isPresented: $showCheck) { SetupCheckView() }
            .fullScreenCover(isPresented: $showWelcome) { WelcomeView() }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var diagnosticsReport: String {
        let ext = ExternalDisplay.isConnected ? "connected" : "none"
        let mode = ExternalDisplay.resolution.map { ExternalDisplay.name(of: $0) } ?? "auto"
        let apps = GuestStore.shared.apps.count
        let ownProc = GuestProcess.isAvailable ? (ownProcess ? "on" : "off") : "unavailable"
        return """
        iDesk Diagnostics v\(UpdateChecker.current)
        Device: \(Device.summary)
        External Display: \(ext) (mode=\(mode))
        Isolated Guest Process: \(ownProc)
        Guest Apps: \(apps)
        """
    }

    private func labeled<Content: View>(_ title: LocalizedStringKey, systemImage: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage).font(.subheadline)
            content()
        }
        .padding(.vertical, 2)
    }
}
