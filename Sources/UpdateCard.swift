#if WINGTYPE_UPDATES
import AppKit
import SwiftUI
import Sparkle

@MainActor
final class WingTypeUpdateController {
    let updater: SPUUpdater
    private let driver: WingTypeUpdateDriver

    init(model: App) {
        driver = WingTypeUpdateDriver(hostBundle: .main, delegate: nil)
        driver.model = model
        updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: model)
    }
}

// Only replace the ordinary version offer. Sparkle still handles download,
// verification, installation, release notes and exceptional update flows.
@MainActor
final class WingTypeUpdateDriver: SPUStandardUserDriver, NSWindowDelegate {
    weak var model: App?
    private var panel: NSWindow?
    private var completion: ((SPUUserUpdateChoice) -> Void)?

    override func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState,
                                  reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard let model, !item.isInformationOnlyUpdate, !item.isMajorUpgrade,
              !item.isCriticalUpdate, item.releaseNotesURL == nil, item.infoURL == nil,
              item.itemDescription?.isEmpty != false, item.installationType == "application" else {
            super.showUpdateFound(with: item, state: state, reply: reply)
            return
        }
        // Retire the standard checking UI, including its cancellation callback.
        super.dismissUpdateInstallation()
        guard model.updateSafe, panel == nil else { reply(.dismiss); return }
        let card = UpdateCard(model: model, version: item.displayVersionString, stage: state.stage,
                              offMode: model.updateMode == .automatic || model.updateMode == .notify ? .notify : .manual) {
            [weak self] choice in self?.finish(choice)
        }
        let host = NSHostingView(rootView: card)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = tr("WingType 软件更新","WingType Software Update")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(ink)
        window.contentView = host
        window.delegate = self
        window.center()
        panel = window
        completion = reply
        if state.userInitiated || NSApp.isActive { window.makeKeyAndOrderFront(nil) }
        else { window.orderFront(nil) }
    }

    private func finish(_ choice: SPUUserUpdateChoice) {
        guard let reply = completion else { return }
        guard choice != .install || model?.updateSafe == true else { NSSound.beep(); return }
        if choice == .skip { model?.updateReady = false }
        clearPanel()
        reply(choice)
    }

    private func clearPanel() {
        completion = nil
        panel?.delegate = nil
        panel?.close()
        panel = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        finish(.dismiss)
        return false
    }

    override func showUpdateInFocus() {
        if let panel { panel.makeKeyAndOrderFront(nil) }
        else { super.showUpdateInFocus() }
    }

    override func dismissUpdateInstallation() {
        clearPanel()
        super.dismissUpdateInstallation()
    }
}

struct UpdateCard: View {
    @ObservedObject var model: App
    let version: String
    let stage: SPUUserUpdateStage
    let offMode: UpdateMode
    let choose: (SPUUserUpdateChoice) -> Void
    private var pending: Bool { stage == .installing }

    var automatic: Binding<Bool> {
        Binding(get: { model.updateMode == .automatic },
                set: { model.chooseUpdates($0 ? .automatic : offMode) })
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().scaledToFit().frame(width: 84, height: 84).accessibilityHidden(true)
            Text(pending ? tr("更新已就绪","Update ready") : tr("WingType 有新版本","WingType update available"))
                .font(.system(size: 21, weight: .semibold)).padding(.top, 10)
            HStack(spacing: 10) {
                Text(model.version).foregroundColor(subdued)
                Image(systemName: "arrow.right").font(.system(size: 12, weight: .medium)).foregroundColor(subdued)
                Text(version).fontWeight(.semibold).foregroundColor(lime)
            }
            .font(.system(size: 15).monospacedDigit())
            .accessibilityElement(children: .combine)
            .padding(.top, 8)

            HStack(spacing: 12) {
                Toggle(tr("今后自动更新","Update automatically"), isOn: automatic)
                .toggleStyle(.checkbox).tint(lime)
                .disabled(!model.updateControlsEnabled)
                .help(tr("后台检查并下载，退出 WingType 时安装。","Download in the background and install on quit."))
                Spacer(minLength: 0)
                Button(tr("跳过此版本","Skip this version")) { choose(.skip) }
                    .buttonStyle(.plain).foregroundColor(subdued)
                    .accessibilityIdentifier("skip-version")
            }
            .font(.system(size: 13)).padding(.top, 29)
            HStack(spacing: 12) {
                Button { choose(.dismiss) } label: {
                    Text(pending ? tr("退出时安装","Install on Quit") : tr("稍后提醒","Remind Me Later"))
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(UpdatePill(primary: false))
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("later")
                Button { choose(.install) } label: {
                    Text(pending ? tr("重启并安装","Install & Relaunch") : tr("安装更新","Install Update"))
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(UpdatePill(primary: true))
                .keyboardShortcut(.defaultAction)
                .disabled(!model.updateSafe)
                .accessibilityIdentifier("install-update")
            }
            .padding(.top, 17)
        }
        .padding(.horizontal, 26).padding(.top, 23).padding(.bottom, 25)
        .frame(width: 414)
        .background(ink.ignoresSafeArea())
        .foregroundColor(.white)
        .preferredColorScheme(.dark)
    }
}

private struct UpdatePill: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold))
            .foregroundColor(primary ? ink : .white)
            .background(primary ? lime : Color.white.opacity(0.09), in: Capsule())
            .contentShape(Capsule())
            .opacity(!enabled ? 0.42 : configuration.isPressed ? 0.62 : 1)
    }
}
#endif
