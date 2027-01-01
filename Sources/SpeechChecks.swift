import AppKit
import Speech

enum SpeechSignal:Equatable {
    case unknown,checking,permission,key,locked,dictation,language,unavailable,failed,connected,recognized
    var good:Bool {self == .connected || self == .recognized}
    var warning:Bool {!good && self != .unknown && self != .checking}
    var title:String {
        switch self {
        case .unknown:return tr("未检测","Not tested")
        case .checking:return tr("检测中","Checking")
        case .permission:return tr("待授权","Permission needed")
        case .key:return tr("未配置","Not set up")
        case .locked:return tr("密钥不可读","Key unavailable")
        case .dictation:return tr("请开启听写","Enable Dictation")
        case .language:return tr("缺少普通话资源","Mandarin unavailable")
        case .unavailable:return tr("暂不可用","Unavailable")
        case .failed:return tr("检测未通过","Check failed")
        case .connected:return tr("已接通","Connected")
        case .recognized:return tr("识别成功","Transcribed")
        }
    }
}

// Each test owns its own task. Replacing the object invalidates all pending
// synthesis, Keychain and service callbacks, even when reselecting the same model.
final class SpeechCheck {
    let engine:Engine
    var sample:MandarinSample?
    var local:LocalSpeech.Attempt?
    var cloud:Probe?
    init(_ engine:Engine){self.engine=engine}
    func cancel(){
        sample?.cancel();sample=nil
        local?.cancel();local=nil
        cloud?.cancel();cloud=nil
    }
}

extension App {
    func speechSignal(_ target:Engine)->SpeechSignal {
        if let p=target.provider {
            switch keys[p] ?? .checking {
            case .missing:return .key
            case .blocked:return .locked
            case .checking:return .unknown
            default:break
            }
        } else if !speechOK {return .permission}
        if pendingCheck?.engine==target {return .checking}
        if target == .system {
            if let problem=localProblem {
                switch (problem.family,problem.code) {
                case ("LSR",201):return .dictation
                case ("LSR",102):return .language
                case ("AF",1700):return .permission
                case ("WT",1):return .unavailable
                default:return .failed
                }
            }
            if engine == .system && !localAvailable {return .unavailable}
        }
        guard let report=reports[target] else{return .unknown}
        guard report.ok else{return .failed}
        return report.tested ? .recognized:.connected
    }
    func expireSpeechChecks(now:Date=Date()){
        let expired=reports.filter{$0.value.ok && now.timeIntervalSince($0.value.checked)>900}.keys
        for target in expired {reports.removeValue(forKey:target)}
    }
    func cancelCheck(){
        guard let check=pendingCheck else{return}
        pendingCheck=nil;check.cancel()
    }
    func finishCheck(_ check:SpeechCheck,ok:Bool,message:String,issue:LocalSpeechIssue?=nil){
        guard check === pendingCheck else{return}
        cancelCheck()
        if check.engine == .system {
            if let issue,issue.family=="AF",issue.code==1110 {
                localProblem=nil
                record(.system,false,tr("未识别到测试样音，请稍后重试。","No sample recognized. Try again later.")+" · "+issue.tag,tested:false)
                return
            }
            localProblem=issue
            if ok {localAvailable=true}
        }
        record(check.engine,ok,message,tested:check.engine == .system)
    }
    func checkSpeech(_ target:Engine){
        guard !busy,guideStep==nil,!controller.savingProvider,pendingCheck?.engine != target else{return}
        if let p=target.provider {
            guard keys[p]?.usable == true else{return}
        } else if !speechOK {return}
        cancelCheck()
        if reports[target]?.ok == true {reports.removeValue(forKey:target)}
        let check=SpeechCheck(target)
        pendingCheck=check
        #if !FIXTURE
        DispatchQueue.main.asyncAfter(deadline:.now()+(target.cloud ? 15:9)){[weak self,weak check] in
            guard let self,let check else{return}
            self.finishCheck(check,ok:false,message:tr("检测超时，请重试","Check timed out. Try again."))
        }
        if let p=target.provider {
            controller.credentials.fetch(p){[weak self,weak check] result in
                guard let self,let check,check === self.pendingCheck else{return}
                do {
                    let probe=Probe(engine:target,key:try result.get())
                    check.cloud=probe
                    probe.result={ [weak self,weak check] ok,text in
                        guard let check else{return}
                        self?.finishCheck(check,ok:ok,message:text)
                    }
                    probe.run(workspace:self.workspace)
                } catch {self.finishCheck(check,ok:false,message:error.localizedDescription)}
            }
        } else {checkMandarin(check)}
        #endif
    }
    private func checkMandarin(_ check:SpeechCheck){
        let sample=MandarinSample()
        check.sample=sample
        sample.generate{[weak self,weak check] frames in
            guard let self,let check,check === self.pendingCheck else{return}
            guard !frames.isEmpty else{
                self.finishCheck(check,ok:false,message:tr("系统未能生成普通话样音，可稍后重试。","Unable to generate a Mandarin sample. Try again later."));return
            }
            guard let r=self.controller.refreshMandarin(),
                let task=LocalSpeech.apple(r,terms:[],basic:true,reply:{[weak self,weak check] text,final,issue in
                    guard let self,let check,check === self.pendingCheck else{return}
                    if let issue {self.finishCheck(check,ok:false,message:issue.message,issue:issue)}
                    else if final {
                        let ok=text?.contains(where:{$0.isLetter}) == true
                        self.finishCheck(check,ok:ok,message:ok ? tr("普通话样音识别成功","Mandarin sample recognized"):tr("未识别到样音，请重试","No sample recognized. Try again."))
                    }
                }) else {
                    self.finishCheck(check,ok:false,message:LocalSpeechIssue.unavailable.message,issue:.unavailable);return
                }
            check.local=task
            frames.forEach(task.append)
            task.end()
        }
    }
    // Only explicit changes in Models initiate a cloud handshake. Restoring a
    // preference on launch, saving a key and browsing cards never send a request.
    func selectSpeech(_ target:Engine){
        let before=engine
        choose(target)
        guard before != engine,engine==target else{return}
        if target.cloud && reports[target]?.ok==true {return}
        checkSpeech(target)
    }
    func checkLocalIfNeeded(){
        guard engine == .system,speechOK,reports[.system]==nil else{return}
        checkSpeech(.system)
    }
    func openDictationSettings(){
        returnToSpeechCheck=true
        if !NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!) {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.keyboard")!)
        }
    }
}
