import AppKit
import AVFoundation
import Speech

final class Controller {
    let hotkey=Shortcut()
    private static func mandarin()->SFSpeechRecognizer? {
        SFSpeechRecognizer(locale:Locale(identifier:"zh-CN"))
    }
    private lazy var speech=Self.mandarin()
    var engine:Engine = .system
    var device=""
    var vocabulary=Vocabulary("")
    var workspace=""
    var cloudTerms=false
    var polish=false // Native Message cleanup only
    var polishModel:TextModel?
    private var selectedText:TextModel?
    private var polishJob:PolishJob?
    func refreshMandarin()->SFSpeechRecognizer? {
        speech=Self.mandarin()
        return speech
    }
    var localSpeechAvailable:Bool {
        guard let speech else{return false}
        return speech.isAvailable && speech.supportsOnDeviceRecognition
    }
    var configuring=false // Shortcut capture or setup guide
    var savingProvider=false
    let credentials:Credentials
    init(store:CredentialStore=Vault(prefs:.standard)) {
        credentials=Credentials(store:store)
    }
    var polishDiagnostic:(TextModel,CheckResult)->Void={_,_ in}
    var diagnostic:(Engine,Bool,String)->Void={_,_,_ in}
    private var cloud:Cloud?
    private var skipped=tr("未找到输入框","No input field")
    private func invalidateTarget(_ reason:String) {
        guard insert != nil else{return}
        skipped=reason;destination=nil
        if polishJob != nil {showPolishWait()}
    }
    var hold=false
    var auto=true
    var appendPeriod=true
    var status:(String)->Void={_ in}
    var hud:(String,Float,Bool)->Void={_,_,_ in}
    var history:([Dictation])->Void={_ in}
    private var results=RecentDictations()
    private var origin=DictationSource(name:tr("WingType · 试录","WingType · Preview"))
    var session=Session()
    private var started=0.0,ended=0.0,lastFrame=0.0

    private var microphone:Mic?
    private var pcm=PCM()
    private var local:LocalSpeech?
    var beforeCapture:()->Void={}
    var localFailure:(LocalSpeechIssue)->Void={_ in}
    private var partial=""
    private(set) var manual=false
    private var insert:((String)->InsertionResult)?
    private var expectsInsertion=false
    var showRecovery:(_ text:String,_ incomplete:Bool)->Void={_,_ in}
    private var destination:Target? {
        didSet {insert=destination?.paste}
    }
    private var timer:Timer?
    private var busyVoice=false
    private var clock:Double {ProcessInfo.processInfo.systemUptime}
    func setup(){
        hotkey.active={ [weak self] in self?.session.phase != .idle }
        hotkey.editingInApp={NSApp.isActive}
        hotkey.toggleMode={ [weak self] in self?.hold == false }
        hotkey.pressed={ [weak self] in
            guard let s=self else{return}
            if !s.hold && s.session.phase == .capturing && !s.manual {s.release()}
            else if s.session.phase == .idle {s.start(manual:false)}
        }
        hotkey.released={ [weak self] in
            if let s=self,s.hold && !s.manual {s.release()}
        }
        hotkey.moved={ [weak self] in self?.invalidateTarget(tr("检测到按键或点击，未上屏","Key or click · Not inserted")) }
        hotkey.abort={ [weak self] in self?.cancel(tr("已取消","Canceled")) }
        #if !FIXTURE
        if !configuring {hotkey.install()}
        #endif
        for n in [NSWorkspace.willSleepNotification,NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName:n,object:nil,queue:.main){[weak self]_ in
                self?.hotkey.down=false;self?.cancel(tr("已停止录音","Recording stopped"));self?.credentials.suspend()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main){[weak self] note in
            guard let s=self,let dest=s.destination,let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {return}
            if app.processIdentifier != dest.pid {s.invalidateTarget(tr("已切换应用","Switched apps"))}
        }
    }
    func changeEngine(_ choice:Engine){
        cancel(tr("已停止录音","Recording stopped"))
        engine=choice
    }
    func alert(_ text:String){
        status(text);hud(text,0,false)
    }
    private func prepare(manual:Bool){
        started=clock;lastFrame=0;ended=0
        self.manual=manual
        expectsInsertion=auto && !manual
        selectedText=polishModel
        destination=nil;busyVoice=false
        pcm=PCM();partial=""
    }
    #if FIXTURE
    var fixtureSession:URLSession?
    func fixtureAnchor(_ target:Target)->Int {
        let id=session.begin()!
        prepare(manual:false)
        destination=target
        return id
    }
    func fixtureProbe(_ id:Int,first:Bool=true,read:(Bool)->Target?)->Bool {
        probeFocus(id,first:first,read:read)
    }
    var fixtureDestination:Target? {destination}
    func fixtureMove(){invalidateTarget("Focus changed")}
    func fixtureDuplicate(_ text:String){finish(text)}
    func fixtureFinish(_ text:String,manual:Bool=true,write:((String)->InsertionResult)?=nil){
        precondition(session.begin() != nil)
        prepare(manual:manual)
        origin=DictationSource(name:tr("WingType · 试录","WingType · Preview"))
        skipped=tr("试录完成 · 仅预览","Preview only")
        insert=write
        precondition(session.release())
        ended=clock
        finish(text)
    }
    func fixtureUnavailableSpeech(manual:Bool){
        precondition(engine == .system && session.phase == .idle)
        startAuthorized(manual:manual,recognizer:nil)
    }
    #endif
    func start(manual:Bool){
        guard session.phase == .idle,!configuring else{return}
        guard !savingProvider else {alert(tr("正在保存配置，完成后请再按一次","Saving. Try again shortly."));return}
        guard AVCaptureDevice.authorizationStatus(for:.audio) == .authorized else {alert(tr("请先在 WingType 开启麦克风","Allow microphone access first"));return}
        if engine == .system && SFSpeechRecognizer.authorizationStatus() != .authorized {
            alert(tr("请先授权系统语音识别","Allow Speech Recognition"));return
        }
        beforeCapture()
        if engine == .system {
            speech=Self.mandarin()
        }
        startAuthorized(manual:manual,recognizer:engine == .system ? speech:nil)
    }
    private func startAuthorized(manual:Bool,recognizer:SFSpeechRecognizer?){
        // Stop before starting the mic or any remote work if on-device speech is unavailable.
        if engine == .system {
            guard let r=recognizer,r.isAvailable,r.supportsOnDeviceRecognition else {
                localFailure(.unavailable)
                alert(tr("本机中文听写不可用，未录音或上传","On-device Chinese unavailable. Nothing recorded or uploaded."));return
            }
        }
        // Capture before asynchronous work or focus changes. Never store a window title.
        let front=manual ? nil:NSWorkspace.shared.frontmostApplication
        if let front,Target.sensitiveFocus(front) {
            alert(tr("请离开受保护的输入区域后再听写，未录音","Leave the protected field to dictate. No audio captured."))
            return
        }
        let originalPID=front?.processIdentifier
        let source=DictationSource(name:manual ? tr("WingType · 试录","WingType · Preview"):front?.localizedName,bundleID:front?.bundleIdentifier)
        if let provider=engine.provider {
            do {
                _=try Wire.request(engine,workspace:workspace,key:"check",id:"local")
                switch credentials.state(provider) {
                case .missing:throw Vault.Issue(errSecItemNotFound)
                case .blocked:throw Vault.Issue(errSecInteractionNotAllowed)
                default:break
                }
            } catch {
                diagnostic(engine,false,error.localizedDescription)
                alert(error.localizedDescription);return
            }
        }
        guard let id=session.begin() else{return}
        prepare(manual:manual)
        origin=source
        status(tr("麦克风启动中…","Starting microphone…"))
        hud(tr("麦克风启动中…","Starting microphone…"),0,true)
        skipped=manual ? tr("试录完成 · 仅预览","Preview only") : tr("自动上屏已关闭","Auto-insert off")
        if engine.cloud {
            configureCloud(id)
        } else if let recognizer {
            let terms=Array(vocabulary.words.prefix(80))
            local=LocalSpeech(make:{basic,reply in
                guard let r=basic ? Self.mandarin():recognizer else{return nil}
                return LocalSpeech.apple(r,terms:terms,basic:basic,reply:reply)
            },receive:{[weak self] text,final,issue in
                guard let s=self,s.session.valid(id),s.polishJob==nil else{return}
                if let text,!text.isEmpty {s.partial=text}
                if let issue {
                    s.localFailure(issue)
                    s.fail(issue.message)
                } else if final {
                    if s.session.phase == .finishing {s.finish(text ?? "")}
                    else {s.fail(tr("系统提前结束，已停止","Speech ended early"))}
                }
            })
        }
        do {
            let mic=Mic();microphone=mic
            try mic.start(device:device){[weak self] b in
                guard let s=self,s.session.valid(id),s.session.phase == .capturing else{return}
                s.feed(b)
            }
        } catch {cancel(tr("麦克风启动失败，请检查输入设备","Check your microphone"));return}
        if !manual && originalPID == getpid() {
            expectsInsertion=false
            skipped=tr("已保存到「听写」","Saved in Dictation")
        } else if !manual && auto {
            destination=Target.snapshot(prepare:true)
            skipped=Target.failure
            if destination?.pid != originalPID {invalidateTarget(tr("已切换应用","Switched apps"))}
            if destination?.mode == .container {scheduleFocusProbe(id,first:true)}
        }
        connectIfNeeded(id)
        guard session.valid(id) else{return}
        timer=Timer.scheduledTimer(withTimeInterval:0.18,repeats:true){[weak self] _ in
            guard let s=self,s.session.valid(id),s.session.phase == .capturing else{return}
            if s.lastFrame==0 && s.clock-s.started>3 {s.fail(tr("未收到音频帧，请检查输入设备","No audio. Check microphone."));return}
            if s.lastFrame>0 && s.clock-s.lastFrame>2 {s.fail(tr("麦克风连接中断","Microphone disconnected"));return}
            if AVCaptureDevice.authorizationStatus(for:.audio) != .authorized {s.cancel(tr("麦克风未授权","Microphone access required"));return}
            // A consumed press may not be reflected in the combined session flags.
            // The active tap reports its own release; polling is for passive monitors.
            if !s.manual && s.hold && !s.hotkey.isolated && s.clock-s.started>0.45 && !s.hotkey.isHeld {
                s.hotkey.down=false;s.release();return
            }
            if s.clock-s.started>(s.engine == .system ? 55:600) {
                s.invalidateTarget(tr("已到录音上限","Time limit reached"));s.release()
            }
        }
    }
    // A web editor may arrive after the first AX query. Only resolve it
    // early in the same recording, never at polish completion or paste time.
    private func scheduleFocusProbe(_ id:Int,first:Bool){
        DispatchQueue.main.asyncAfter(deadline:.now()+(first ? 0.22:0.33)){[weak self] in
            guard let self,self.probeFocus(id,first:first,read:{Target.snapshot(surfaceHint:$0)}) else{return}
            self.scheduleFocusProbe(id,first:false)
        }
    }
    @discardableResult
    private func probeFocus(_ id:Int,first:Bool,read:(Bool)->Target?)->Bool {
        guard session.valid(id),session.phase == .capturing,let initial=destination,
              initial.mode == .container,clock-started<0.8 else{return false}
        guard let ready=read(initial.editorSurface),initial.sameWindow(ready) else{
            invalidateTarget(tr("无法确认原输入位置 · 已保留","Original focus unavailable · Saved"))
            return false
        }
        if ready.mode == .paste, ready.field != nil {
            destination=ready
            return false
        }
        // Notion and other web editors can publish a stable placeholder
        // before the editable control exists. Don't chase a different one.
        return first && ready.mode == .container &&
            ((initial.field==nil && ready.field==nil) || initial.sameInput(ready))
    }
    private func configureCloud(_ id:Int){
        let service=Cloud(engine,terms:vocabulary.hints(for:engine,enabled:cloudTerms),polish:polish && selectedText == nil)
        cloud=service
        service.update={ [weak self] t in if self?.session.valid(id)==true {self?.partial=t} }
        service.failed={ [weak self] error in if self?.session.valid(id)==true {self?.fail(error)} }
        service.complete={ [weak self] t in if self?.session.valid(id)==true {self?.finish(t)} }
    }
    private func connectIfNeeded(_ id:Int){
        // Capture immediately. Cloud queues bounded PCM until the key and
        // minimum hold time are both ready. Release may precede key delivery.
        if let service=cloud,let provider=engine.provider {
            credentials.fetch(provider){ [weak self,weak service] result in
                guard let s=self,s.session.valid(id),let service,s.cloud === service else{return}
                switch result {
                case .failure(let error):s.fail(error.localizedDescription)
                case .success(let key):
                    DispatchQueue.main.asyncAfter(deadline:.now()+max(0,0.30-(s.clock-s.started))){[weak self,weak service] in
                        guard let s=self,s.session.valid(id),let service,s.cloud === service else{return}
                        service.start(workspace:s.workspace,key:key)
                    }
                }
            }
        }
    }
    #if FIXTURE
    func fixtureReplay(_ socket:ReplaySocket,write:@escaping(String)->InsertionResult){
        guard engine.cloud,let id=session.begin() else{preconditionFailure()}
        prepare(manual:false)
        insert=write
        configureCloud(id)
        guard let service=cloud else{preconditionFailure()}
        // More than one frame, with a short tail queued before the handshake.
        service.append([Float](repeating:0.02,count:1601))
        lastFrame=clock;busyVoice=true;started-=0.4
        release()
        service.fixtureOpen(socket)
    }
    func fixtureCloud(_ onStart:@escaping(String,Int,Bool)->Void) {
        guard let id=session.begin() else{preconditionFailure()}
        prepare(manual:true)
        configureCloud(id)
        guard let service=cloud else{preconditionFailure()}
        service.fixtureStart=onStart
        connectIfNeeded(id)
        service.append([Float](repeating:0.02,count:1600))
        lastFrame=clock;busyVoice=true;started-=0.4
    }
    #endif
    private func feed(_ b:AVAudioPCMBuffer){
        guard let frame=pcm.convertedBuffer(b),let ptr=frame.floatChannelData?[0] else {fail(tr("麦克风格式发生变化","Audio format changed"));return}
        let float=UnsafeBufferPointer(start:ptr,count:Int(frame.frameLength))
        if float.isEmpty{return}
        let rms=sqrt(float.reduce(Float(0)){$0+$1*$1}/Float(float.count))
        if lastFrame==0 {status(tr("正在听写 · Esc 取消","Listening · Esc to cancel"))}
        let previousSecond=Int(lastFrame-started)
        lastFrame=clock
        if rms>0.003 {busyVoice=true}
        if let service=cloud {service.append(Array(float))} else {
            local?.append(frame)
            guard session.phase == .capturing else{return}
        }
        let sec=Int(clock-started)
        let time=String(format:"%02d:%02d",sec/60,sec%60)
        if engine == .system && sec>=45 && sec != previousSecond {
            let left=max(0,55-sec)
            status(tr("还可录音 \(left) 秒","\(left) seconds left"))
        }
        let part=partial.isEmpty ? (engine == .system ? tr("听写中 · 最长 55 秒","Listening · 55 s limit") : engine.title):String(partial.suffix(18))
        hud(time+"   "+part,min(1,sqrt(rms)*3.2),true)
    }
    func release(){
        guard session.phase == .capturing else {return}
        ended=clock
        if ended-started<0.3 {cancel(tr("短按已忽略","Short press ignored"));return}
        guard session.release() else{return}
        timer?.invalidate();timer=nil
        microphone?.stop();microphone=nil
        guard lastFrame>0 else {cancel(tr("麦克风还没就绪，请等波形出现","Wait for the waveform"));return}
        guard busyVoice else {cancel(tr("已收到音频，音量过低或静音","Audio too quiet"));return}
        hud(tr("正在收尾…","Finishing…"),0,true);status(tr("正在收尾…","Finishing…"))
        let id=session.id
        DispatchQueue.main.asyncAfter(deadline:.now()+(engine.cloud ? 40:10)){[weak self] in
            guard let s=self,s.session.valid(id),s.polishJob==nil else {return}
            s.fail(tr("等待超时","Timed out"))
        }
        if let service=cloud {service.end()} else {local?.end()}
    }
    private func reset(){
        polishJob?.cancel();polishJob=nil;selectedText=nil
        cloud?.close();cloud=nil
        session.stop();timer?.invalidate();timer=nil
        microphone?.stop();microphone=nil;local?.stop();local=nil
        partial="";destination=nil
    }
    func cancel(_ text:String){
        guard session.phase != .idle else{return}
        reset();alert(text)
    }
    private func fail(_ reason:String){
        guard polishJob==nil else{return}
        if engine.cloud {diagnostic(engine,false,reason)}
        let part=Format.paragraph(partial)
        reset()
        if !part.isEmpty {
            store(part,tr("未完成 · 请核对","Incomplete · Review"))
            notifyResult(reason+tr(" · 部分文字已留存"," · Partial text saved"),
                         recovery:part,incomplete:true)
        } else {alert(reason)}
    }
    private func notifyResult(_ message:String,recovery:String?,incomplete:Bool=false){
        guard expectsInsertion,auto,let recovery,!recovery.isEmpty else{alert(message);return}
        status(message)
        showRecovery(recovery,incomplete)
    }
    private func store(_ text:String,_ label:String,quick:String?=nil,original:String?=nil,edit:EditOutcome = .quick,rejected:String?=nil,delivery:String?=nil){
        results.insert(Dictation(source:origin,text:text,report:label,engine:engine,quickDraft:quick,original:original,edit:edit,rejected:rejected,delivery:delivery))
        history(results.items)
    }
    func clear(){
        results.clear()
        if session.phase == .idle {origin=DictationSource(name:nil)}
        history([])
    }
    private func showPolishWait(){
        let message:String
        if auto && !manual {
            message=insert == nil
                ? tr("仍在润色 · 结果仅留在听写记录","Polishing · History only")
                : tr("润色满 3 秒将使用原稿","Using draft after 3s")
        } else {
            message=tr("仍在润色 · Esc 取消本次听写","Still polishing · Esc cancels dictation")
        }
        status(message);hud(message,0,true)
    }
    private func finish(_ raw:String){
        guard session.phase == .finishing,polishJob == nil else{return}
        let text=Format.sentence(vocabulary.apply(Format.paragraph(raw)),appendPeriod:appendPeriod)
        if let model=selectedText,!text.isEmpty {
            // Keep the live destination until delivery. A click or app switch
            // while waiting invalidates it even if the original app returns.
            if let destination,destination.field==nil {
                invalidateTarget(tr("无法确认输入框 · 已保留","Field unavailable · Saved"))
            }
            diagnostic(engine,true,tr("听写成功","Transcribed"))
            let job=PolishJob(),id=session.id
            polishJob=job
            cloud?.close();cloud=nil
            local?.stop();local=nil
            let label=tr("正在润色…","Polishing…")
            status(label);hud(label,0,true)
            #if FIXTURE
            let transport=fixtureSession
            #else
            let transport:URLSession?=nil
            #endif
            DispatchQueue.main.asyncAfter(deadline:.now()+2){[weak self,weak job] in
                guard let self,let job,self.session.valid(id),self.polishJob===job else{return}
                self.showPolishWait()
            }
            // The timer ends polishing only. Delivery still goes through the
            // same single commit and target checks as a successful reply.
            let budget:Double? = auto && !manual ? 3:nil
            job.run(model,text:text,workspace:workspace,credentials:credentials,budget:budget,session:transport){[weak self,weak job] result,ms in
                guard let self,let job,self.session.valid(id),self.polishJob===job else{return}
                let original=raw == text ? nil:raw
                let decision:PolishGuard.Decision
                let detail:String
                switch result {
                case .failure(let issue):
                    let timedOut=issue is PolishJob.Timeout || (issue as? URLError)?.code == .timedOut
                    self.polishDiagnostic(model,timedOut ? .timeout:.failure(issue.localizedDescription))
                    decision=PolishGuard.Decision(text:text,edit:timedOut ? .timedOut:.failed)
                    detail=issue is PolishJob.Timeout
                        ? tr("已等待润色 3 秒 · ","Waited 3s for polish · ")
                        : issue.localizedDescription+" · "
                case .success(let output):
                    self.polishDiagnostic(model,.success)
                    decision=PolishGuard.resolve(output,for:text)
                    switch decision.edit {
                    case .unchanged:detail=tr("AI 返回原文 · ","AI returned the draft · ")
                    case .rejected:detail=tr("AI 改动未通过校验 · ","AI edit failed checks · ")
                    default:detail=""
                    }
                }
                self.commit(decision.text,quick:decision.text==text ? nil:text,original:original,
                            note:model.title+" · "+detail,edit:decision.edit,rejected:decision.suggestion,ms:ms,
                            failed:decision.edit == .failed || decision.edit == .timedOut)
            }
            return
        }
        if !text.isEmpty {diagnostic(engine,true,tr("听写成功","Transcribed"))}
        commit(text)
    }

    // One terminal transition for quick, accepted and fallback drafts. Retire
    // the session before calling out to Accessibility or notifying observers.
    private func commit(_ text:String,quick:String?=nil,original:String?=nil,note:String="",edit:EditOutcome = .quick,rejected:String?=nil,ms:Int=0,failed:Bool=false){
        guard session.phase == .finishing else{return}
        let write=auto && !manual ? insert:nil
        let review=Format.repetitive(text) || (quick.map(Format.repetitive) ?? false)
        reset()
        guard !text.isEmpty else{alert(tr("没有识别到文字","No speech detected"));return}
        let delivery:InsertionResult=review ? .withheld(tr("疑似重复，请核对","Possible repeat · Review"))
            : (write?(text) ?? .withheld(skipped))
        let outcome=delivery.message
        let lapse=Int(max(0,(clock-ended)*1000))
        let timing=Dictation.timing(total:lapse,polish:edit == .quick ? nil:ms)
        let report=timing+(edit == .quick ? " · ":"\n")+note+outcome
        store(text,report,quick:quick,original:original,edit:edit,rejected:rejected,delivery:outcome)
        let message=edit == .quick ? "\(lapse) ms · "+outcome:edit.label+" · "+outcome
        switch delivery {
        case .sent:alert(message)
        case .withheld:notifyResult(message,recovery:text)
        }
    }
}
