import AVFoundation
import Speech

// Only an allowlisted error family and numeric code leave the recognition callback.
// Don't keep localized descriptions, userInfo, paths or spoken text in diagnostics.
struct LocalSpeechIssue {
    let family:String
    let code:Int
    private init(){family="WT";code=1}
    static let unavailable=LocalSpeechIssue()
    init(_ error:NSError) {
        var current=error
        var best=("OS",error.code)
        for _ in 0..<4 {
            let kind:String
            switch current.domain {
            case "kLSRErrorDomain":kind="LSR"
            case "kAFAssistantErrorDomain":kind="AF"
            default:kind="OS"
            }
            if kind != "OS" {
                best=(kind,current.code)
                if kind != "AF" || current.code != 203 {break}
            }
            guard let next=current.userInfo[NSUnderlyingErrorKey] as? NSError else{break}
            current=next
        }
        (family,code)=best
    }
    var tag:String {"\(family) \(code)"}
    var transient:Bool {
        (family=="LSR" && code==300) || (family=="AF" && [203,1100,1101,1107].contains(code))
    }
    var message:String {
        let action:String
        switch (family,code) {
        case ("WT",1): action=tr("本机听写尚未就绪","Not ready")
        case ("LSR",102): action=tr("请下载中文听写资源","Get Chinese dictation")
        case ("LSR",201): action=tr("请开启系统听写","Enable Dictation")
        case ("AF",1700): action=tr("请允许语音识别","Allow speech access")
        case ("AF",1110): action=tr("没听清，请再说一次","No speech detected")
        case ("AF",1100): action=tr("请先结束其他听写","Stop other dictation")
        case ("LSR",301): action=tr("系统听写已取消","Dictation canceled")
        default: action=tr("本机听写失败","Local speech failed")
        }
        return action+" · "+tag
    }
    var guidance:String {
        switch (family,code) {
        case ("LSR",201):
            return tr("在「系统设置 → 键盘」开启听写，返回后自动检测。","Enable Dictation in System Settings → Keyboard. Return to WingType to recheck.")
        case ("LSR",102):
            return tr("在「系统设置 → 键盘 → 听写」中开启听写，添加普通话，等语言资源就绪再试。","In System Settings → Keyboard → Dictation, enable Dictation and add Mandarin. Wait for the download.")
        case ("AF",1700):
            return tr("在「系统设置 → 隐私与安全性 → 语音识别」中允许 WingType。","Allow WingType in System Settings → Privacy & Security → Speech Recognition.")
        case ("AF",1110):
            return tr("请检查输入设备和音量，看到波形后再说话。","Check your input and volume. Speak once the waveform appears.")
        case ("AF",1100):
            return tr("先结束其他正在使用系统听写的任务，稍后再试。","Stop other dictation sessions and try again.")
        default:
            return tr("请检查「系统设置 → 键盘 → 听写」中的普通话是否可用。仍失败时可反馈上方错误码。","Check Mandarin under System Settings → Keyboard → Dictation. If it persists, share the error code above.")
        }
    }
}

// Owned by one Controller session. All events are delivered on the main queue.
final class LocalSpeech {
    typealias Reply = (String?,Bool,LocalSpeechIssue?) -> Void
    struct Attempt {
        let append:(AVAudioPCMBuffer)->Void
        let end:()->Void
        let cancel:()->Void
    }
    typealias Factory = (Bool,@escaping Reply)->Attempt?
    private let make:Factory
    private let receive:Reply
    private var attempt:Attempt?
    private var generation=0
    private var stopped=false,ended=false
    private var startFrames=[AVAudioPCMBuffer]()
    private var startCount=0
    private var canReplay=true
    private var retrying=false
    private var deadline=0.0
    private var now:Double {ProcessInfo.processInfo.systemUptime}

    init(make:@escaping Factory,receive:@escaping Reply) {
        self.make=make;self.receive=receive
    }
    static func apple(_ recognizer:SFSpeechRecognizer,terms:[String],basic:Bool,reply:@escaping Reply)->Attempt? {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              recognizer.isAvailable,recognizer.supportsOnDeviceRecognition else{return nil}
        let req=SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition=true
        req.shouldReportPartialResults=true
        if !basic {
            req.taskHint = .dictation
            req.addsPunctuation=true
            req.contextualStrings=Array(terms.prefix(80))
        }
        let task=recognizer.recognitionTask(with:req){result,error in
            let text=result?.bestTranscription.formattedString
            let final=result?.isFinal ?? false
            let issue=error.map{LocalSpeechIssue($0 as NSError)}
            DispatchQueue.main.async{reply(text,final,issue)}
        }
        return Attempt(append:{req.append($0)},end:{req.endAudio()},cancel:{[recognizer] in
            withExtendedLifetime(recognizer){task.cancel()}
        })
    }
    private func clearStart(){
        canReplay=false;startFrames.removeAll();startCount=0
    }
    func append(_ frame:AVAudioPCMBuffer){
        guard !stopped,!ended else{return}
        if generation==0 {
            deadline=now+3
            guard start(basic:false) else{return}
        }
        // Keep only the beginning, never a rolling suffix. Never replay a truncated sentence.
        if canReplay {
            startCount+=Int(frame.frameLength)
            if startCount>48000 || now>deadline {
                clearStart()
                if retrying {stop();receive(nil,false,retryIssue);return}
            } else {startFrames.append(frame)}
        }
        attempt?.append(frame)
    }
    func end(){
        guard !stopped,!ended else{return}
        ended=true;attempt?.end()
    }
    func stop(){
        stopped=true;generation+=1;clearStart()
        attempt?.cancel();attempt=nil
    }
    private var retryIssue:LocalSpeechIssue?
    private func start(basic:Bool)->Bool {
        generation+=1
        let token=generation
        attempt=make(basic){[weak self] text,final,issue in
            guard let self,!self.stopped,self.generation==token else{return}
            self.handle(text,final,issue)
        }
        guard attempt != nil else{
            stop()
            receive(nil,false,retryIssue ?? .unavailable)
            return false
        }
        return true
    }
    private func handle(_ text:String?,_ final:Bool,_ issue:LocalSpeechIssue?){
        if let text,!text.isEmpty {clearStart()}
        if let issue,issue.transient,canReplay,!startFrames.isEmpty,now<=deadline,!retrying,!final {
            retrying=true;retryIssue=issue
            generation+=1
            attempt?.cancel();attempt=nil
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25){[weak self] in
                guard let self,!self.stopped,self.start(basic:true) else{return}
                for frame in self.startFrames {self.attempt?.append(frame)}
                self.clearStart()
                if self.ended {self.attempt?.end()}
            }
            return
        }
        if final || issue != nil {stop()}
        receive(text,final,issue)
    }
}
