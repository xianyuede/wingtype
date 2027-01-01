#if WINGTYPE_UPDATES
import AppKit
import SwiftUI
import Sparkle

extension AppLanguage {
    static let updateLanguage = current

    // Set the language before AppKit caches bundle localizations. This domain
    // lasts only for this process and leaves macOS language preferences alone.
    static func configureUpdateLanguage() {
        let prefs = UserDefaults.standard
        let domain = UserDefaults.argumentDomain
        var arguments = prefs.volatileDomain(forName:domain)
        arguments["AppleLanguages"] = [updateLanguage.rawValue]
        prefs.setVolatileDomain(arguments,forName:domain)
    }
}

enum UpdateMode: String, CaseIterable {
    case automatic, notify, manual
    var title: String {
        switch self {
        case .automatic: return tr("自动更新","Automatic updates")
        case .notify: return tr("仅提醒","Notify me")
        case .manual: return tr("仅手动检查","Check manually")
        }
    }
}

extension App: SPUUpdaterDelegate, NSMenuItemValidation {
    private var updater: SPUUpdater? { updateController?.updater }
    var updateControlsEnabled: Bool {
        !busy && controller.session.phase == .idle && !controller.configuring &&
        !controller.savingProvider && !savingGuide && guideStep == nil && capture == nil &&
        pendingCheck == nil
    }
    var updateSafe: Bool {
        updateControlsEnabled && Clipboard.restore == nil && !hud.recovery.isVisible
    }
    var canRequestUpdate: Bool { updateAvailable && updateControlsEnabled && updater?.canCheckForUpdates == true }

    @MainActor func startUpdates() {
        guard !installHint, updateController == nil else { return }
        // An absent preference means the user has not chosen yet. Never infer consent.
        let controller = WingTypeUpdateController(model:self)
        updateController=controller
        do {
            try controller.updater.start()
            let spark = controller.updater
            if prefs.bool(forKey:"updates.answered.v1") {
                updateMode = spark.automaticallyChecksForUpdates ? (spark.automaticallyDownloadsUpdates ? .automatic : .notify) : .manual
            }
            updateObservation=spark.observe(\.canCheckForUpdates,options:[.new]) { [weak self] _,_ in
                DispatchQueue.main.async { self?.objectWillChange.send() }
            }
            updateAvailable=true
        } catch { updateController=nil }
    }
    func chooseUpdates(_ mode:UpdateMode) {
        guard let updater, updateAvailable, updateControlsEnabled else { return }
        // Sparkle only accepts automatic downloads while automatic checks are on.
        // Switch them on in dependency order and off in reverse order.
        if mode != .manual && !updater.automaticallyChecksForUpdates {
            updater.automaticallyChecksForUpdates=true
        }
        if updater.automaticallyDownloadsUpdates != (mode == .automatic) {
            updater.automaticallyDownloadsUpdates = mode == .automatic
        }
        if mode == .manual && updater.automaticallyChecksForUpdates {
            updater.automaticallyChecksForUpdates=false
        }
        prefs.set(true,forKey:"updates.answered.v1")
        updateMode = updater.automaticallyChecksForUpdates ? (updater.automaticallyDownloadsUpdates ? .automatic : .notify) : .manual
    }
    @objc func checkUpdates() {
        guard canRequestUpdate && updateSafe else { return }
        updater?.checkForUpdates()
    }
    func addUpdateItem(to menu:NSMenu,at index:Int=0) {
        let item=menu.insertItem(withTitle:tr("检查更新…","Check for Updates…"),
            action:#selector(checkUpdates),keyEquivalent:"",at:index)
        item.target=self
    }
    func validateMenuItem(_ item:NSMenuItem)->Bool {
        item.action != #selector(checkUpdates) || (canRequestUpdate && updateSafe)
    }
    func updaterShouldPromptForPermissionToCheck(forUpdates updater:SPUUpdater)->Bool { false }
    func updater(_ updater:SPUUpdater,mayPerform updateCheck:SPUUpdateCheck) throws {
        guard updateSafe, updateCheck != .updatesInBackground || updateMode == .automatic || updateMode == .notify else {
            throw NSError(domain:"WingType.Update",code:1,userInfo:[NSLocalizedDescriptionKey:
                tr("当前无法检查更新，请稍后再试。","Updates are paused. Please try again later.")])
        }
    }
    func updater(_ updater:SPUUpdater,willInstallUpdateOnQuit item:SUAppcastItem,
                 immediateInstallationBlock handler:@escaping ()->Void)->Bool {
        updateReady=true
        return false // Sparkle waits for a normal quit. Do not call the immediate installer.
    }
    func updater(_ updater:SPUUpdater,willInstallUpdate item:SUAppcastItem) { updateReady=true }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if updateReady && !updateSafe {
            status=tr("请等当前操作完成后再退出更新。","Finish your current task before quitting to update.")
            return .terminateCancel
        }
        return .terminateNow
    }
}

struct UpdateConsent: View {
    @ObservedObject var model: App
    var body: some View {
        HStack(spacing:10) {
            VStack(alignment:.leading,spacing:5) {
                Text(tr("允许自动更新 WingType 吗？","Allow automatic updates?")).font(.system(size:14,weight:.semibold))
                Text(tr("后台检查并下载新版本，退出应用时安装。","Check and download in the background. Install on quit."))
                    .caption().fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            Button(tr("仅手动","Manual only")){model.chooseUpdates(.manual)}.buttonStyle(Pill()).fixedSize()
            Button(tr("允许","Allow")){model.chooseUpdates(.automatic)}.buttonStyle(Pill(primary:true)).fixedSize()
        }.card(15).disabled(!model.updateControlsEnabled)
    }
}

struct UpdateSettings: View {
    @ObservedObject var model:App
    var detail:String {
        if !model.updateAvailable {return tr("当前无法更新，请从「应用程序」打开正式版。","Open the installed app in Applications to update.")}
        if model.updateReady {return tr("新版本已就绪，退出应用时安装。关闭窗口不会退出。","Update ready. Quit the app to install. Closing the window keeps it running.")}
        switch model.updateMode {
        case .automatic: return tr("后台检查并下载，退出 WingType 时安装。","Download in the background and install when WingType quits.")
        case .notify: return tr("发现新版本时提醒，由你决定是否下载。","Get notified about new versions and choose when to download.")
        default: return tr("点击「检查更新」或左下角的版本号，手动检查新版。","Click Check for Updates or the version at the lower left.")
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack {
                Label(tr("软件更新","Software updates"),systemImage:"arrow.triangle.2.circlepath")
                    .font(.system(size:15,weight:.semibold))
                Text("v"+model.version).caption()
                Spacer()
                Button(tr("检查更新…","Check for Updates…"),action:model.checkUpdates)
                    .buttonStyle(Pill()).disabled(!model.canRequestUpdate)
            }
            if model.language != AppLanguage.updateLanguage {
                Text(tr("更新窗口会在下次启动 WingType 时切换语言。","Update dialogs will use the new language next time WingType starts."))
                    .caption().fixedSize(horizontal:false,vertical:true)
            }
            HStack(spacing:15) {
                Text(detail).caption().fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                ChoiceMenu(title:tr("更新方式","Update preference"),value:(model.updateMode ?? .manual).title,
                           symbol:"clock.arrow.circlepath") {
                    ForEach(UpdateMode.allCases,id:\.self) { mode in
                        Button {model.chooseUpdates(mode)} label:{
                            if model.updateMode==mode {Label(mode.title,systemImage:"checkmark")}
                            else {Text(mode.title)}
                        }
                    }
                }.disabled(!model.updateControlsEnabled || !model.updateAvailable)
            }
        }.card(18)
    }
}
#endif
