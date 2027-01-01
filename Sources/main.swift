import AppKit
import SwiftUI
#if WINGTYPE_UPDATES
import Sparkle
#endif
import Speech
import AVFoundation

final class App:NSObject,NSApplicationDelegate,NSWindowDelegate,ObservableObject {
    // Installation-specific labels must distinguish the test app from WingType.
    static let displayName=Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? "WingType"
    let hud=HUD()
    #if FIXTURE
    let controller=fixtureController()
    let prefs=AppLanguage.defaults
    #else
    let controller=Controller()
    let prefs=UserDefaults.standard
    #endif
    #if WINGTYPE_UPDATES
    var updateObservation: NSKeyValueObservation?
    var updateController: WingTypeUpdateController?
    @Published var updateMode: UpdateMode?
    @Published var updateReady = false
    @Published var updateAvailable = false
    #endif
    var icon:NSStatusItem!
    var window:NSWindow!
    @Published var page=0
    @Published private(set) var language=AppLanguage.current
    static func needsInstallHint(path:String,readOnly:Bool)->Bool {
        readOnly && (path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/"))
    }
    let installHint=App.needsInstallHint(path:Bundle.main.bundlePath,
        readOnly:(try? Bundle.main.bundleURL.resourceValues(forKeys:[.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true)
    @Published var guideStep:Int?
    @Published private(set) var savingGuide=false
    @Published var localAvailable=false
    @Published var pendingCheck:SpeechCheck?
    @Published var localProblem:LocalSpeechIssue?
    var returnToSpeechCheck=false
    var localSheetVisible=false
    @Published var micDenied=false
    @Published var speechDenied=false
    @Published var practiceHint=false
    var modelReminder:String? {
        // Wait for all local metadata before showing the card. Never fetch key values here.
        guard !keys.values.contains(where:{$0.usable}),
              Provider.allCases.allSatisfy({(keys[$0] ?? .checking) != .checking}) else{return nil}
        return keys.values.contains(.blocked) ?
            tr("密钥暂不可读，请检查配置","Key unavailable. Check access."):
            tr("一个百炼密钥，听写和润色都能用","One key for speech and polish")
    }
    var needsSpeechDefault:Bool {engine == .system && prefs.object(forKey:"engine") == nil}
    // Only a successful key save may fill empty slots. Opening Models or editing a
    // workspace must not switch an existing on-device user to cloud recognition.
    func applyKeyDefaults(for provider:Provider){
        guard provider == .aliyun,keys[provider]?.usable == true,!busy else{return}
        if needsSpeechDefault {choose(.streaming)}
        if textModel == nil {chooseText(.qwen)}
    }
    var usingRecommended:Bool {engine == .streaming && textModel == .qwen}
    func useRecommendedModels(){
        guard !busy,keys[.aliyun]?.usable == true else{return}
        choose(.streaming)
        chooseText(.qwen)
    }
    // Never replace an existing or inaccessible credential from onboarding.
    func saveGuideKey(_ raw:String,completion:@escaping (String?)->Void){
        guard guideStep==2,!busy,!savingGuide else{return}
        let key=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard keys[.aliyun] == .missing,!key.isEmpty else{
            completion(tr("请检查密钥状态","Check your key status."));return
        }
        savingGuide=true
        controller.savingProvider=true
        controller.credentials.write(.aliyun,key:key){[weak self] result in
            guard let self else{return}
            self.savingGuide=false
            self.controller.savingProvider=false
            switch result {
            case .success:
                self.clearReports(.aliyun)
                if self.guideStep==2 {self.applyKeyDefaults(for:.aliyun)}
                completion(nil)
            case .failure(let error):completion(error.localizedDescription)
            }
        }
    }
    let permissionPanel=PermissionPanel()
    func setLanguage(_ value:AppLanguage){
        guard !busy,!savingGuide,value != language else{return}
        permissionPanel.close()
        AppLanguage.current=value
        language=value
        installMenus()
        status=engine.title
    }
    static func holdPreference(_ prefs:UserDefaults)->Bool {
        // 0 means Hold, 1 means Tap. An absent preference used to decode as 0.
        (prefs.object(forKey:"style") as? Int) == 0
    }
    static func needsGuide(_ prefs:UserDefaults)->Bool {
        if prefs.object(forKey:"setupComplete") != nil {return !prefs.bool(forKey:"setupComplete")}
        // Do not interrupt existing users when upgrading from pre-guide builds.
        return !["key","engine","style","input","dictionary","workspace"].contains{prefs.object(forKey:$0) != nil}
    }
    func showGuide(){
        guard !busy,capture==nil else{return}
        controller.configuring=true
        controller.hotkey.shutdown()
        practiceHint=false
        guideStep=0
    }
    func moveGuide(to step:Int){
        guard !savingGuide,guideStep != nil else{return}
        permissionPanel.close()
        guideStep=step
        if step==2 {controller.credentials.inspect(.aliyun)}
        refresh()
    }
    func finishGuide(){
        guard !savingGuide else{return}
        endCapture()
        permissionPanel.close()
        // Closing the window on a disk image should not skip setup after copying.
        if !installHint {prefs.set(true,forKey:"setupComplete")}
        guideStep=nil;controller.configuring=false;page=0
        #if !FIXTURE
        controller.hotkey.install()
        #endif
        refresh()
        checkLocalIfNeeded()
    }
    @Published var status=""
    @Published var phase:Phase = .idle
    @Published var level:Float=0
    @Published var history=[Dictation]()
    @Published var readingID:UUID?
    @Published var devices=[InputDevice]()
    @Published var trusted=false
    @Published var isolated=false
    @Published var type4MeRunning=false
    @Published var lastShortcut:Date?
    @Published var accessRechecked=false
    private var recovery=ShortcutRecovery()
    private var wakeObservers:[NSObjectProtocol]=[]
    var version:String {Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"}
    @Published var authorized=false
    @Published var speechOK=false
    @Published var manual=false
    @Published var engine:Engine = .system
    @Published var input=""
    @Published var shortcut=1
    @Published var hold=false
    @Published var auto=true
    @Published var appendPeriod=true
    @Published var words=Vocabulary.initial
    @Published var workspace=""
    @Published var cloudTerms=false
    @Published var polish=false
    @Published private(set) var textModel:TextModel?
    @Published private(set) var polishing=false
    var polishResults=[TextModel:CheckResult]()
    @Published var textReports=[TextModel:Report]()
    func chooseText(_ value:TextModel?){
        guard !busy else{return}
        if let value,keys[value.provider]?.usable != true {return}
        if textModel != value {setPolishing(false)}
        textModel=value
        prefs.set(value?.rawValue,forKey:"textModel")
    }
    func setPolishing(_ enabled:Bool){
        guard !busy else{return}
        if enabled {
            guard let textModel,keys[textModel.provider]?.usable == true else{return}
        }
        polishing=enabled
        controller.polishModel=enabled ? textModel:nil
        prefs.set(controller.polishModel?.rawValue,forKey:"polishConsent.v2")
    }
    @Published var keys=[Provider:Vault.State]()
    @Published var reports=[Engine:Report]()
    @Published var legacyHost=false
    struct Report {
        let checked=Date()
        var ok:Bool
        var text:String
        var tested:Bool
        var speechStatus:String {
            if !ok {return tr("检测异常","Error")}
            return tested ? tr("识别成功","Transcribed"):tr("仅连接成功","Connected only")
        }
    }
    func record(_ model:Engine,_ ok:Bool,_ text:String,tested:Bool=true){
        if pendingCheck?.engine==model {cancelCheck()}
        if model == .system && ok {localProblem=nil;localAvailable=true}
        let recognized=ok && (tested || reports[model]?.tested == true)
        reports[model]=Report(ok:ok,text:text,tested:recognized)
    }
    func refreshKeys(){
        for p in Provider.allCases {controller.credentials.inspect(p)}
    }
    func clearReports(_ p:Provider) {
        if pendingCheck?.engine.provider==p {cancelCheck()}
        if let text=TextModel.offered(by:p) {textReports.removeValue(forKey:text);polishResults.removeValue(forKey:text)}
        for model in p.models {reports.removeValue(forKey:model)}
    }
    func updateSettings(_ p:Provider,host:String)throws{
        guard !busy else{throw Problem(tr("听写结束后再修改","Finish dictating before editing settings."))}
        if p == .aliyun {
            guard let normalized=Wire.normalize(host) else{throw Problem(tr("地址无效，请粘贴北京 API Host 或 llm- 开头的 ID","Enter the Beijing API host or llm- workspace ID."))}
            workspace=normalized
            prefs.set(workspace,forKey:"workspace")
            legacyHost=false
        }
        clearReports(p);apply()
        if engine.provider==p {
            status=engine.title+tr(" · 已配置"," · Configured")
            prefs.set(engine.rawValue,forKey:"engine")
        }
    }
    func afterRemoval(_ p:Provider){
        if textModel?.provider==p {chooseText(nil)}
        if engine.provider==p {
            choose(.system)
            // This is a fallback after removal, not an explicit preference for Apple.
            prefs.removeObject(forKey:"engine")
        } else if Engine.restored(prefs).provider==p {prefs.removeObject(forKey:"engine")}
        if p == .aliyun {workspace=Wire.normalize(prefs.string(forKey:"workspace") ?? "") ?? "";apply()}
        clearReports(p)
    }

    @Published private(set) var capture:KeyCapture?
    private var keyMonitor:Any?
    private var captureTimer:Timer?
    func beginCapture(){
        guard !busy,capture==nil,!controller.configuring else{return}
        window.makeFirstResponder(nil)
        controller.configuring=true
        controller.hotkey.shutdown()
        capture=KeyCapture()
        keyMonitor=NSEvent.addLocalMonitorForEvents(matching:[.flagsChanged,.keyDown,.keyUp,.leftMouseDown,.rightMouseDown]){[weak self] event in
            guard let me=self,me.capture != nil else{return event}
            if !me.window.isKeyWindow {me.endCapture();return event}
            if event.type == .leftMouseDown || event.type == .rightMouseDown {
                me.endCapture()
                return nil
            }
            me.recordKey(event)
            return nil
        }
        captureTimer=Timer.scheduledTimer(withTimeInterval:12,repeats:false){[weak self] _ in self?.endCapture()}
    }
    func recordKey(_ event:NSEvent){
        guard var draft=capture else{return}
        switch draft.handle(event){
        case .waiting,.invalid:capture=draft
        case .cancelled:endCapture()
        case .saved(let index):
            shortcut=index
            save()
            endCapture()
        }
    }
    func endCapture(){
        guard capture != nil else{return}
        if let monitor=keyMonitor {NSEvent.removeMonitor(monitor)}
        keyMonitor=nil
        captureTimer?.invalidate();captureTimer=nil
        capture=nil
        controller.configuring=false
        #if !FIXTURE
        controller.hotkey.install()
        #endif
    }
    func windowDidResignKey(_ notification:Notification){endCapture()}
    func windowShouldClose(_ sender:NSWindow)->Bool {!savingGuide}
    func windowWillClose(_ notification:Notification){
        readingID=nil
        endCapture()
        if guideStep != nil {finishGuide()} else {permissionPanel.close()}
    }
    var busy:Bool {phase != .idle}
    var keyName:String {Shortcut.displayName(shortcut)}
    var preferencesOK:Bool {authorized && (engine != .system || speechOK)}
    // Keep the app menu and the status menu available independently.
    // Nil targets leave secure-field access control to the AppKit responder.
    func installEditingMenu(){
        let main=NSMenu()
        let appMenu=NSMenu()
        let appItem=main.addItem(withTitle:Self.displayName,action:nil,keyEquivalent:"")
        appItem.submenu=appMenu
        #if WINGTYPE_UPDATES
        addUpdateItem(to:appMenu)
        #endif
        appMenu.addItem(withTitle:tr("退出 \(Self.displayName)","Quit \(Self.displayName)"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file=NSMenu(title:tr("文件","File"))
        main.addItem(withTitle:file.title,action:nil,keyEquivalent:"").submenu=file
        file.addItem(withTitle:tr("关闭窗口","Close Window"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit=NSMenu(title:tr("编辑","Edit"))
        main.addItem(withTitle:tr("编辑","Edit"),action:nil,keyEquivalent:"").submenu=edit
        for (name,action,key) in [(tr("剪切","Cut"),#selector(NSText.cut(_:)),"x"),(tr("拷贝","Copy"),#selector(NSText.copy(_:)),"c"),
                                  (tr("粘贴","Paste"),#selector(NSText.paste(_:)),"v"),(tr("全选","Select All"),#selector(NSText.selectAll(_:)),"a")] {
            edit.addItem(withTitle:name,action:action,keyEquivalent:key)
        }
        NSApp.mainMenu=main
    }
    func installMenus(){
        installEditingMenu()
        let menu=NSMenu()
        for (name,sel,k) in [(tr("打开 \(Self.displayName)","Open \(Self.displayName)"),#selector(open),""),(tr("听写设置","Input Settings"),#selector(settings),","),(tr("模型配置","Models"),#selector(models),""),(tr("复制最近一次","Copy last dictation"),#selector(copyLatest),""),(tr("清空记录","Clear history"),#selector(clear),""),(tr("退出 \(Self.displayName)","Quit \(Self.displayName)"),#selector(quit),"q")] {
            let item=menu.addItem(withTitle:name,action:sel,keyEquivalent:k);item.target=self
        }
        #if WINGTYPE_UPDATES
        addUpdateItem(to:menu,at:menu.numberOfItems-1)
        #endif
        icon.menu=menu
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        signal(SIGPIPE,SIG_IGN)
        NSApp.appearance=NSAppearance(named:.darkAqua)
        icon=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        let mark=NSImage(named:"WingType-MenuBarTemplate")
        mark?.size=NSSize(width:18,height:18)
        mark?.isTemplate=true
        icon.button?.image=mark
        icon.button?.title=mark==nil ? "WT":""
        icon.button?.toolTip=Self.displayName
        icon.button?.setAccessibilityLabel(Self.displayName)
        #if FIXTURE
        precondition(mark?.isTemplate==true && NSApp.activationPolicy() == fixturePolicy)
        precondition(NSImage(named:"WingType-Mark") != nil)
        #endif
        installMenus()
        #if !FIXTURE
        if Self.needsGuide(prefs) {
            if installHint {prefs.set(false,forKey:"setupComplete")}
            showGuide()
        } else if CommandLine.arguments.contains("--show-guide") {showGuide()}
        else {prefs.set(true,forKey:"setupComplete")}
        #endif
        #if WINGTYPE_UPDATES
        startUpdates()
        #endif
        let n=prefs.object(forKey:"key") as? Int ?? 1
        shortcut=Shortcut.keys.indices.contains(n) ? n:1
        hold=Self.holdPreference(prefs)
        auto=prefs.object(forKey:"paste") as? Bool != false
        appendPeriod=prefs.object(forKey:"appendPeriod") as? Bool != false
        input=prefs.string(forKey:"input") ?? ""
        words=prefs.string(forKey:"dictionary") ?? Vocabulary.initial
        let oldHost=prefs.string(forKey:"workspace") ?? ""
        legacyHost=Wire.normalize(oldHost)==nil
        workspace=Wire.normalize(oldHost) ?? ""
        cloudTerms=prefs.bool(forKey:"cloudTerms")
        polish=prefs.bool(forKey:"messagePolish")
        textModel=TextModel(rawValue:prefs.string(forKey:"textModel") ?? "")
        polishing=textModel != nil && prefs.string(forKey:"polishConsent.v2")==textModel?.rawValue
        controller.polishModel=polishing ? textModel:nil
        engine=Engine.restored(prefs)
        controller.credentials.changed={ [weak self] p,state in
            self?.keys[p]=state
            if state == .blocked || state == .missing {self?.clearReports(p)}
        }
        #if FIXTURE
        if ProcessInfo.processInfo.environment["QV_REPLAY_CHECK"] != nil {
            runSpeechReplays()
            return
        }
        if ProcessInfo.processInfo.environment["QV_EDIT_CHECK"] != nil {
            testEditingMenu(self)
            return
        }
        if ProcessInfo.processInfo.environment["QV_C01_CHECK"] != nil {
            runCredentialFixture(self)
            return
        }
        if let mode=ProcessInfo.processInfo.environment["QV_SETTINGS_CHECK"] {
            keys[.aliyun] = .configured
            if mode=="write" {
                prefs.removePersistentDomain(forName:AppLanguage.fixtureDomain)
                precondition(Self.needsGuide(prefs))
                showGuide()
                setLanguage(.english)
                precondition(guideStep==0 && language == .english)
                guideStep=1
                finishGuide()
                precondition(!Self.needsGuide(prefs))
                try! updateSettings(.aliyun,host:"llm-test.cn-beijing.maas.aliyuncs.com")
                choose(.message)
                chooseText(.qwen)
                precondition(!polishing)
                setPolishing(true)
                precondition(controller.polishModel == .qwen)
                shortcut=12;hold=false;cloudTerms=true;save()
                testBackupAndDiagnostics(self)
                words="扣得克斯 => Codex"
                let packed=try! WordBook(words).addingPack()
                let imported=try! WordBackup(data:WordBackup(WordBook(packed)).data())
                storeBook(imported.book.raw,recoverable:true)
                precondition(controller.vocabulary.apply("扣得克斯 和 claude code")=="Codex 和 Claude Code")
                precondition(prefs.synchronize())
            } else {
                precondition(previousBook==nil)
                precondition(language == .english && !Self.needsGuide(prefs))
                precondition(textModel == .qwen && polishing && controller.polishModel == .qwen)
                keys[.deepseek] = .configured
                chooseText(.deepseek)
                precondition(!polishing && controller.polishModel == nil && engine == .message)
                setPolishing(true);afterRemoval(.deepseek)
                precondition(!polishing && textModel == nil && engine == .message)
                prefs.removeObject(forKey:"setupComplete")
                precondition(!Self.needsGuide(prefs))
                setLanguage(.chinese)
                precondition(engine == .message && workspace=="llm-test" && cloudTerms && shortcut==12 && !hold)
                precondition(prefs.string(forKey:"dictionaryBefore06")=="扣得克斯 => Codex")
                precondition(Vocabulary(words).words==WordBook.pack && Vocabulary(words).apply("扣得克斯")=="Codex")
                try! updateSettings(.aliyun,host:"")
                precondition(workspace.isEmpty && engine == .message)
                prefs.removePersistentDomain(forName:AppLanguage.fixtureDomain)
            }
            print("OK isolated settings",mode)
            exit(0)
        }
        engine = .system
        input="";words=Vocabulary.initial;workspace="";legacyHost=false;cloudTerms=false;polish=false
        #endif
        devices=InputDevice.list()
        trusted=AXIsProcessTrusted()
        controller.engine=engine
        status=engine.title+tr(" · 已设为默认"," · Default")
        controller.polishDiagnostic={ [weak self] model,result in self?.polishResults[model]=result }
        controller.beforeCapture={ [weak self] in self?.cancelCheck() }
        controller.localFailure={ [weak self] issue in
            self?.localProblem=issue
            self?.record(.system,false,issue.message)
        }
        controller.diagnostic={ [weak self] model,ok,text in self?.record(model,ok,text) }
        apply()
        controller.status={ [weak self] msg in
            guard let me=self else{return}
            me.status=msg;me.phase=me.controller.session.phase;me.manual=me.controller.manual
            if !me.busy {me.level=0}
        }
        controller.hud={ [weak self] s,a,ongoing in
            self?.hud.show(s,a,ongoing)
            if ongoing {self?.level=a}
        }
        controller.showRecovery={ [weak self] text,incomplete in
            self?.hud.recover(text,incomplete:incomplete){[weak self] value in
                self?.copyText(value,notify:false) ?? false
            }
        }
        controller.history={ [weak self] items in
            if let id=self?.readingID,!items.contains(where:{$0.id==id}) {self?.readingID=nil}
            self?.history=items
            if items.isEmpty {self?.hud.recovery.dismissCard()}
        }
        for name in [NSWorkspace.willSleepNotification,NSWorkspace.sessionDidResignActiveNotification] {
            wakeObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName:name,object:nil,queue:.main
            ){[weak self] _ in
                self?.cancelCheck()
                self?.reports.removeAll()
                self?.hud.recovery.dismissCard()
            })
        }
        controller.hotkey.received={ [weak self] in self?.lastShortcut=Date() }
        controller.setup()
        refresh()
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:896,height:596),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title=Self.displayName;window.titleVisibility = .hidden;window.titlebarAppearsTransparent=true
        window.isReleasedWhenClosed=false
        window.delegate=self
        // AppKit owns the full-size content rect, including the transparent title bar.
        let host=NSHostingView(rootView:AppShell(model:self))
        host.sizingOptions=[]
        window.contentView=host
        window.contentMinSize=NSSize(width:896,height:596)
        window.setContentSize(window.contentMinSize)
        window.center()
        #if !FIXTURE
        wakeObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main
        ){[weak self] notification in
            guard let self,self.engine == .system || self.localSheetVisible,
                  let app=notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier=="com.apple.systempreferences" else{return}
            self.returnToSpeechCheck=true
        })
        #endif
        for name in [NSWorkspace.didWakeNotification,NSWorkspace.sessionDidBecomeActiveNotification] {
            wakeObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName:name,object:nil,queue:.main
            ){[weak self] _ in
                self?.controller.credentials.resumed()
                self?.refresh()
                self?.checkLocalIfNeeded()
            })
        }
        Timer.scheduledTimer(withTimeInterval:1.2,repeats:true){[weak self]_ in self?.refresh()}
        #if FIXTURE
        window.ignoresMouseEvents=true
        window.orderBack(nil)
        #else
        open()
        checkLocalIfNeeded()
        #endif
        #if FIXTURE
        if let path=ProcessInfo.processInfo.environment["QV_PAGES"] {runPages(self,path)}
        #endif
    }
    func apply(){
        let c=controller
        c.hotkey.index=shortcut;c.hold=hold;c.auto=auto;c.device=input
        c.appendPeriod=appendPeriod
        c.workspace=workspace;c.vocabulary=Vocabulary(words);c.cloudTerms=cloudTerms;c.polish=polish
    }
    // Keep a single recovery point in memory until the next edit or quit.
    @Published private(set) var previousBook:String?
    func undoBookChange(){
        guard let previousBook else{return}
        storeBook(previousBook)
    }
    func storeBook(_ raw:String,recoverable:Bool=false){
        guard !busy,raw != words else{return}
        if prefs.object(forKey:"dictionaryBefore06")==nil {prefs.set(words,forKey:"dictionaryBefore06")}
        previousBook=recoverable ? words:nil
        words=raw
        save()
    }
    func save(){
        guard !busy else{return}
        apply()
        prefs.set(appendPeriod,forKey:"appendPeriod")
        prefs.set(input,forKey:"input");prefs.set(hold ? 0:1,forKey:"style")
        prefs.set(shortcut,forKey:"key");prefs.set(auto,forKey:"paste")
        prefs.set(words,forKey:"dictionary");prefs.set(cloudTerms,forKey:"cloudTerms");prefs.set(polish,forKey:"messagePolish")
    }
    func choose(_ option:Engine){
        guard !busy else{return}
        if let p=option.provider,keys[p]?.usable != true {return}
        prefs.set(option.rawValue,forKey:"engine")
        guard option != engine else{return}
        if pendingCheck?.engine != option {cancelCheck()}
        engine=option
        status=engine.title+tr(" 已选择"," selected")
        controller.changeEngine(engine);refresh()

    }
    func applicationDidBecomeActive(_ notification:Notification){
        guard window != nil else{return}
        let recheck=returnToSpeechCheck && (engine == .system || localSheetVisible)
        returnToSpeechCheck=false
        if recheck {
            if pendingCheck?.engine == .system {cancelCheck()}
            reports.removeValue(forKey:.system)
        }
        refresh()
        if recheck {checkSpeech(.system)}
    }
    func recheckAccess(){
        guard !busy,capture == nil else{return}
        refresh(force:true)
        accessRechecked=true
    }
    func revealCurrentApp(){
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }
    func refresh(force:Bool=false){
        #if FIXTURE
        if ProcessInfo.processInfo.environment["QV_PAGES"] != nil {return}
        #endif
        expireSpeechChecks()
        if page==1 || page==5 {
            let running = !NSRunningApplication.runningApplications(withBundleIdentifier:"com.type4me.app").isEmpty
            if type4MeRunning != running {type4MeRunning=running}
        }
        let ax=AXIsProcessTrusted()
        let changed=ax != trusted
        if changed {
            if ax {permissionPanel.close()}
            trusted=ax
            accessRechecked=false
            if !ax && !controller.manual {controller.cancel(tr("辅助功能已关闭","Accessibility disabled"))}
        }
        #if !FIXTURE
        let shortcut=controller.hotkey
        let reinstall=recovery.needsInstall(trusted:ax,changed:changed,live:shortcut.isolated,
            occupied:busy || capture != nil || shortcut.down || controller.configuring,
            force:force,now:ProcessInfo.processInfo.systemUptime)
        if reinstall && capture == nil {shortcut.install()}
        #endif
        let filter=controller.hotkey.isolated
        if isolated != filter {isolated=filter}
        let mic=AVCaptureDevice.authorizationStatus(for:.audio)
        let speech=SFSpeechRecognizer.authorizationStatus()
        if authorized != (mic == .authorized) {authorized=mic == .authorized}
        let changedSpeech=speechOK != (speech == .authorized)
        if changedSpeech {
            speechOK=speech == .authorized
            if !speechOK {
                if pendingCheck?.engine == .system {cancelCheck()}
                reports.removeValue(forKey:.system)
                localProblem=nil;localAvailable=false
            }
        }
        let micBlocked=mic == .denied || mic == .restricted
        let speechBlocked=speech == .denied || speech == .restricted
        if micDenied != micBlocked {micDenied=micBlocked}
        if speechDenied != speechBlocked {speechDenied=speechBlocked}
        if guideStep == nil && engine == .system && speechOK {
            let available=controller.localSpeechAvailable
            if localAvailable != available {localAvailable=available}
        }
        if changedSpeech && speechOK && window != nil && (engine == .system || localSheetVisible) {
            checkSpeech(.system)
        }
        if !busy && page==1 {
            let now=InputDevice.list()
            if now.map({$0.id}) != devices.map({$0.id}) {devices=now}
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{open();return true}
    func applicationWillTerminate(_ n:Notification){cancelCheck();controller.hotkey.shutdown();controller.cancel(tr("退出","Quit"));Clipboard.restore?()}
    @objc func open(){
        guard let window else{return}
        if window.isMiniaturized {window.deminiaturize(nil)}
        window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
    }
    @objc func settings(){guard !savingGuide else{return};if guideStep != nil {finishGuide()};page=1;open()}
    @objc func models(){guard !savingGuide else{return};if guideStep != nil {finishGuide()};page=3;refreshKeys();open()}
    @objc func quit(){NSApp.terminate(nil)}
    @objc func clear(){controller.clear()}
    func copy(_ t:String){_=copyText(t)}
    func copyText(_ t:String,board:NSPasteboard = .general,notify:Bool=true)->Bool {
        guard !t.isEmpty else{return false}
        board.clearContents()
        guard board.setString(t,forType:.string) else{return false}
        if notify && board == .general {hud.show(tr("已复制","Copied"),0,false)}
        return true
    }
    @objc func copyLatest(){copy(history.first?.text ?? "")}
    func test(){
        guard guideStep == nil else{return}
        if !busy {
            if !preferencesOK {authorize();return}
            controller.start(manual:true)
        }else if manual {controller.release()}
    }

    @objc func assist(){
        refresh()
        guard !trusted else{return}
        let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        if NSWorkspace.shared.open(url) {permissionPanel.present(on:window.screen)}
        else {revealCurrentApp()}
    }
    func requestMicrophone(){
        let mic=AVCaptureDevice.authorizationStatus(for:.audio)
        if mic == .notDetermined {
            AVCaptureDevice.requestAccess(for:.audio){[weak self] _ in DispatchQueue.main.async{self?.refresh()}}
        } else if mic != .authorized {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        } else {refresh()}
    }
    func requestSpeech(){
        switch SFSpeechRecognizer.authorizationStatus() {
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization{[weak self] _ in DispatchQueue.main.async{self?.refresh()}}
        case .authorized:refresh()
        default:
            returnToSpeechCheck=true
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")!)
        }
    }
    @objc func authorize(){
        if !authorized {requestMicrophone()}
        else if engine == .system && !speechOK {requestSpeech()}
        else {refresh()}
    }
}
#if WINGTYPE_UPDATES
AppLanguage.configureUpdateLanguage()
#endif
let app=NSApplication.shared
let delegate=App()
#if FIXTURE
app.setActivationPolicy(fixturePolicy)
#else
app.setActivationPolicy(.regular)
#endif
app.delegate=delegate
app.run()
