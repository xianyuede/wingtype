import AppKit
import AVFoundation
import SwiftUI
// Command-line checks should not bring a second app into the Dock.
let fixturePolicy:NSApplication.ActivationPolicy =
    ProcessInfo.processInfo.environment["QV_OFFLINE_RUN"] == nil ? .regular:.accessory

// Use synthetic credentials even when a preview inspects stored models.
func fixtureController()->Controller {
    Controller(store:SlowStore())
}

private func checkBrand(_ app:App,open:String,quit:String){
    let name="WingType Test"
    precondition(Bundle.main.bundleIdentifier=="studio.xianyue.wingtype.fixture")
    precondition(App.displayName==name && app.window.title==name)
    precondition(app.icon.button?.toolTip==name && app.icon.button?.accessibilityLabel()==name)
    precondition(app.icon.menu?.items.first?.title==open && app.icon.menu?.items.last?.title==quit)
    precondition(NSApp.mainMenu?.items.first?.submenu?.items.contains{$0.title==quit} == true)
    precondition(Vocabulary.initial.components(separatedBy:"\n").first=="WingType")
    print("PASS",name,app.version,open,quit)
}

func runPages(_ app:App,_ path:String){
    func snap(_ name:String){
        let view=app.window.contentView!
        guard let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{return}
        view.cacheDisplay(in:view.bounds,to:rep)
        try? rep.representation(using:.png,properties:[:])?.write(to: URL(fileURLWithPath:path+"."+name+".png"))
    }
    app.setLanguage(.chinese)
    checkBrand(app,open:"打开 WingType Test",quit:"退出 WingType Test")
    let recovery=app.hud.recovery
    for (name,text) in [("short","明天下午三点开会。"),("normal","帮我把这份笔记整理成三条待办，先不要发送给其他人。"),("long",String(repeating:"先检查一下样式和功能，然后再决定是否需要调整。",count:12)),("partial","请帮我检查一下这段文字"),("en","Please check the preview before publishing.")] {
        if name=="en" {app.setLanguage(.english)}
        recovery.present(text,incomplete:name=="partial",screen:NSRect(x:0,y:0,width:1024,height:700)){_ in false}
        let v=recovery.contentView!
        v.layoutSubtreeIfNeeded()
        let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!
        v.cacheDisplay(in:v.bounds,to:rep)
        try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path+".card-"+name+".png"))
        recovery.dismissCard()
    }
    app.setLanguage(.chinese)
    app.trusted=true;app.authorized=true;app.isolated=true
    app.engine = .streaming;app.status="千问 3.1 · Streaming · 已就绪"
    app.shortcut=0;app.hold=true
    let examples=[
        ("Codex","com.openai.codex","先帮我整理一下这个项目的目录结构，暂时不用修改代码。"),
        ("备忘录","com.apple.Notes","今天把 WingType 的个人词库和听写设置再检查一遍。"),
        ("Safari 浏览器","com.apple.Safari","查一下 SwiftUI 里怎么处理窗口标题栏和安全区域。"),
        ("信息","com.apple.MobileSMS","我已经看过这两个方案了，下午我们再聊一下。"),
        ("文本编辑","com.apple.TextEdit","让 Claude Code 做一次代码审查，重点看一下异常处理和测试覆盖情况。"),
        ("WingType · 试录","","试一下中英文混合输入。")]
    var history=RecentDictations()
    for n in (0..<50).reversed() {
        let sample=examples[n % examples.count]
        let time=Date().addingTimeInterval(Double(-n*167))
        var entry=Dictation(source:DictationSource(date:time,name:sample.0,bundleID:sample.1.isEmpty ? nil:sample.1),
            text:sample.2,report:n<4
                ? Dictation.timing(total:713,polish:473)+"\nDeepSeek Flash · "+(n==3 ? "输入位置已变化，未上屏":"已直接写入输入框")
                : Dictation.timing(total:186)+" · 已直接写入输入框",engine:.streaming)
        if n==0 {entry.edit = .polished;entry.quickDraft="嗯，"+sample.2}
        if n==1 {entry.edit = .failed}
        if n==2 {entry.edit = .unchanged}
        if n==3 {entry.edit = .timedOut;entry.delivery="输入位置已变化，未上屏"}
        history.insert(entry)
    }
    app.history=history.items
    func more(_ i:Int){
        let names=["welcome","permissions","welcome-en","permissions-en","general-en","settings-en","models-en","permissions-ready-en","dictation-en","dictionary-en",
                   "setup-key-en","setup-key","denied","ready","existing-key","key-blocked","reminder","reminder-models","reminder-en","deepseek-only","short-tap","privacy","models","long-history","reader","reader-wide","reader-timeout","reader-single","local-warning","cloud-ready","models-ready","models-disabled"]
        guard i<names.count else {
            app.readingID=nil
            app.setLanguage(.chinese)
            app.showGuide()
            app.windowWillClose(Notification(name:NSWindow.willCloseNotification))
            precondition(app.guideStep == nil && !app.controller.configuring)
            print("PASS three-step setup, bilingual shell, model reminders, skip and exit")
            NSApp.terminate(nil);return
        }
        switch i {
        case 0:app.type4MeRunning=false;app.trusted=false;app.authorized=false;app.shortcut=6;app.showGuide()
        case 1:app.guideStep=1
        case 2:
            app.moveGuide(to:0);app.setLanguage(.english)
            checkBrand(app,open:"Open WingType Test",quit:"Quit WingType Test")
        case 3:app.guideStep=1;app.authorized=false
        case 4:
            app.finishGuide()
            precondition(app.guideStep==nil && !app.controller.configuring && !App.needsGuide(app.prefs))
            app.page=4;app.authorized=true;app.trusted=true
        case 5:app.page=1
        case 6:app.page=3
        case 7:app.page=5;app.accessRechecked=false
        case 8:
            app.page=0;app.status=app.engine.title;app.setPolishing(true)
            var row=Dictation(source:DictationSource(name:"WingType"),text:"我们先用 Claude Code 看一下这个 PR，先不要合并，端口是 8001。",report:"Test · Quick draft available",engine:.streaming)
            row.quickDraft=TextModel.sample;row.edit = .polished
            app.history=[row]+Array(app.history.prefix(49))
        case 9:app.page=2
        case 10:
            app.showGuide();app.guideStep=2;app.keys[.aliyun] = .missing
            app.beginCapture()
            precondition(app.controller.configuring && app.capture == nil)
        case 11:app.setLanguage(.chinese)
        case 12:
            app.guideStep=1;app.authorized=false;app.micDenied=true;app.trusted=false
        case 13:
            app.micDenied=false;app.authorized=true;app.trusted=true
        case 14:
            app.guideStep=2;app.keys[.aliyun] = .configured
        case 15:app.keys[.aliyun] = .blocked
        case 16:
            app.finishGuide()
            app.choose(.system);app.chooseText(nil)
            app.keys=[.aliyun:.missing,.volcano:.missing,.deepseek:.missing]
            app.history=[];app.speechOK=false
            precondition(!app.polishing && app.modelReminder != nil)
        case 17:app.page=3
        case 18:app.setLanguage(.english)
        case 19:
            app.setLanguage(.chinese);app.keys[.deepseek] = .configured
            precondition(app.textModel == nil && app.engine == .system && app.modelReminder == nil)
        case 20:app.page=1;app.hold=false
        case 21:
            app.engine = .streaming;app.page=5;app.isolated=true
            app.keys[.aliyun] = .saved;app.chooseText(.qwen)
        case 23:
            precondition(app.window.styleMask.contains(.resizable))
            app.setLanguage(.chinese);app.page=0
            let raw="嗯，我们先确认，先确认一下下午的活动安排。展厅现在有两个入口，志愿者说西门离车站很近，东门方便搬设备。还有，呃，还有一个小问题，先不要挪动展台，先不要挪动展台，留出两米宽的通道。大家可以先用胶带标记一下位置，然后请同事走一遍，看看从门口能不能直接看见签到处。还有就是，我想把旧地图留下来，等新路线确定以后再决定什么时候印新的。"
            let result="我们先确认一下下午的活动安排。展厅现在有两个入口，志愿者说西门离车站很近，东门方便搬设备。还有一个小问题，先不要挪动展台，留出两米宽的通道。大家可以先用胶带标记一下位置，然后请同事走一遍，看看从门口能不能直接看见签到处。还有就是，我想把旧地图留下来，等新路线确定以后再决定什么时候印新的。"
            let tail="上周收上来的反馈里有好几位观众提到，入口的海报虽然很大，但活动时间那一行字在阳光下根本看不清楚。与其临时加一块牌子，我更倾向于把时间和楼层放到同一个位置。到时候你帮我看一眼，有没有必要把路线也画在旁边？"
            var entry=Dictation(source:DictationSource(name:"备忘录"),text:result+tail,report:"Qwen Flash",engine:.streaming)
            entry.quickDraft=raw+tail;entry.edit = .polished
            app.history=[entry]
        case 24:app.readingID=app.history.first!.id
        case 25:
            app.window.setContentSize(NSSize(width:1120,height:710))
            precondition(app.window.contentView!.bounds.width>=1100)
        case 26:
            app.window.setContentSize(NSSize(width:896,height:596))
            let row=app.history[0]
            var failed=Dictation(source:row.source,text:row.quickDraft!,report:"Qwen Flash",engine:.streaming)
            failed.edit = .timedOut;failed.original="嗯，"+failed.text
            app.history=[failed]
            app.readingID=app.history[0].id
        case 27:
            app.history[0].edit = .quick;app.history[0].original=nil
        case 28:
            app.readingID=nil;app.engine = .system;app.page=0;app.localAvailable=true;app.speechOK=true
            app.localProblem=LocalSpeechIssue(NSError(domain:"kLSRErrorDomain",code:201))
            app.record(.system,false,app.localProblem!.message)
        case 29:
            app.engine = .streaming;app.keys[.aliyun] = .configured
            app.record(.streaming,true,"连接成功",tested:false)
        case 30:
            app.page=3;app.speechOK=true;app.record(.system,true,"识别成功")
        case 31:
            app.engine = .system
            app.localProblem=LocalSpeechIssue(NSError(domain:"kLSRErrorDomain",code:201))
            app.record(.system,false,app.localProblem!.message)
        default:app.page=3
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.23){snap(names[i]);more(i+1)}
    }
    func next(_ i:Int) {
        guard i<6 else {more(0);return}
        if i == 5 {app.trusted=false;app.isolated=false;app.accessRechecked=true}
        app.page=i
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35){
            app.trusted=i != 5;app.authorized=true;app.isolated=i != 5
            precondition(app.window.frame.size==NSSize(width:896,height:596))
            precondition(app.window.contentView!.bounds.size==app.window.frame.size)
            print("window",app.window.frame.size,"view",app.window.contentView!.bounds.size)
            snap("page"+String(i))
            if i==5 {
                app.trusted=true;app.isolated=false
                DispatchQueue.main.asyncAfter(deadline:.now()+0.1) {
                    snap("passive")
                    app.isolated=true
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.1) {
                        snap("recovered")
                        next(6)
                    }
                }
                return
            }
            if i==1 {
                app.beginCapture()
                DispatchQueue.main.asyncAfter(deadline:.now()+0.15){
                    snap("capture")
                    func event(_ type:NSEvent.EventType,_ code:UInt16,_ flags:UInt)->NSEvent {
                        NSEvent.keyEvent(with:type,location:.zero,modifierFlags:.init(rawValue:flags),timestamp:0,windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
                    }
                    app.recordKey(event(.flagsChanged,61,0x40))
                    precondition(app.shortcut==0 && app.capture?.candidate==1 && app.controller.configuring)
                    app.recordKey(event(.flagsChanged,61,0))
                    precondition(app.shortcut==1 && app.controller.hotkey.index==1 && app.capture==nil && !app.controller.configuring)
                    app.beginCapture()
                    app.recordKey(event(.keyDown,53,0))
                    precondition(app.capture==nil && app.shortcut==1)
                    app.hold=false
                    app.beginCapture()
                    app.recordKey(event(.keyDown,122,NSEvent.ModifierFlags.function.rawValue))
                    precondition(app.shortcut==1 && app.capture?.candidate==9)
                    app.recordKey(event(.keyUp,122,0))
                    precondition(app.controller.hotkey.index==9 && !app.controller.hold && app.capture==nil)
                    print("OK recorder integration")
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.12){
                        snap("toggle")
                        next(i+1)
                    }
                }
            } else {next(i+1)}
        }
    }
    func snapshot<V:View>(_ name:String,_ page:V){
        let view=NSHostingView(rootView:page)
        view.appearance=NSAppearance(named:.darkAqua)
        view.frame=NSRect(origin:.zero,size:view.fittingSize)
        let win=NSWindow(contentRect:view.frame,styleMask:.borderless,backing:.buffered,defer:false)
        win.contentView=view;win.orderBack(nil)
        view.layoutSubtreeIfNeeded()
        if name=="drag" {
            func findDrag(_ v:NSView)->ApplicationDragView? {
                if let source=v as? ApplicationDragView {return source}
                return v.subviews.lazy.compactMap(findDrag).first
            }
            guard let source=findDrag(view) else {fatalError("Missing drag source")}
            let center=source.convert(NSPoint(x:source.bounds.midX,y:source.bounds.midY),to:view)
            print("Drag area",source.bounds.size,view.hitTest(center) === source)
            precondition(source.bounds.width>280 && source.bounds.height>=44 && view.hitTest(center) === source)
        }
        if let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds){
            view.cacheDisplay(in:view.bounds,to:rep)
            try? rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:path+"."+name+".png"))
        }
        win.orderOut(nil)
    }
    func preview(_ provider:Provider){snapshot(provider.rawValue,ProviderSheet(model:app,provider:provider))}
    app.words="Cloud Code => Claude Code\n克劳德扣得 => Claude Code\n扣得克斯 => Codex\nAgent\nHarness\nHermes Agent\nGitHub\nFastAPI\nLangChain"
    let book=WordBook(app.words)
    snapshot("editor",WordEditor(book:book,item:book.entries.first,commit:{_ in}))
    app.keys=[.aliyun:.saved,.volcano:.missing]
    let archive=try! WordBackup(WordBook("扣带 => Codex\n飞翼 => WingType\nSwiftUI"))
    let merge=BackupPanel(backup:archive,source:app.words,commit:{_ in})
    let diag=DiagnosticPanel(snapshot:DiagnosticSnapshot(app),copy:{_ in false})
    snapshot("backup-merge",merge)
    snapshot("backup-export",BackupPanel(backup:archive,source:nil,commit:{_ in}))
    snapshot("backup-conflict",BackupPanel(backup:archive,source:"飞翼 => Other",commit:{_ in}))
    snapshot("diagnostics",diag)
    snapshot("statement",PrivacyStatement())
    snapshot("tutorial",ProviderSheet(model:app,provider:.aliyun,showTutorial:true))
    app.setLanguage(.english)
    snapshot("backup-en",merge)
    snapshot("diagnostics-en",DiagnosticPanel(snapshot:DiagnosticSnapshot(app),copy:{_ in false}))
    snapshot("statement-en",PrivacyStatement())
    snapshot("tutorial-en",ProviderSheet(model:app,provider:.aliyun,showTutorial:true))
    app.setLanguage(.chinese)
    do {
        let state=(app.speechOK,app.localAvailable,app.localProblem,app.reports,app.engine,app.speechDenied)
        app.engine = .streaming;app.speechOK=true;app.speechDenied=false
        app.localProblem=LocalSpeechIssue(NSError(domain:"kLSRErrorDomain",code:201))
        app.record(.system,false,app.localProblem!.message)
        snapshot("local-disabled",LocalModelSheet(model:app))
        app.record(.system,true,"普通话样音识别成功")
        snapshot("local-ready",LocalModelSheet(model:app))
        app.speechOK=false
        snapshot("local-permission",LocalModelSheet(model:app))
        app.setLanguage(.english)
        snapshot("local-en",LocalModelSheet(model:app))
        app.setLanguage(.chinese)
        (app.speechOK,app.localAvailable,app.localProblem,app.reports,app.engine,app.speechDenied)=state
    }
    preview(.aliyun);preview(.volcano)
    app.record(.message,true,"握手成功，本次未发送音频 · 180 ms",tested:false)
    app.record(.streaming,true,"听写成功")
    app.record(.aliyun,false,"HTTP 403")
    snapshot("provider-status",ProviderSheet(model:app,provider:.aliyun,preferred:.message))
    app.setLanguage(.english)
    snapshot("provider-status-en",ProviderSheet(model:app,provider:.aliyun,preferred:.aliyun))
    app.setLanguage(.chinese)
    app.clearReports(.aliyun)
    app.keys[.deepseek] = .missing
    snapshot("deepseek",ProviderSheet(model:app,provider:.deepseek))
    app.chooseText(.qwen)
    snapshot("qwen",ProviderSheet(model:app,provider:.aliyun,textFirst:true))
    app.keys[.aliyun] = .missing
    app.engine = .system
    snapshot("new",ProviderSheet(model:app,provider:.aliyun))
    app.engine = .streaming
    app.keys[.aliyun] = .blocked
    snapshot("blocked",ProviderSheet(model:app,provider:.aliyun))
    app.workspace="llm-example"
    snapshot("dedicated-failure",ProviderSheet(model:app,provider:.aliyun))
    app.keys[.aliyun] = .saved
    app.workspace="llm-example";snapshot("dedicated",ProviderSheet(model:app,provider:.aliyun))
    app.type4MeRunning=true
    precondition(!app.controller.configuring && !app.controller.savingProvider)
    precondition(app.hud.panel.level.rawValue>NSWindow.Level.floating.rawValue && app.hud.panel.ignoresMouseEvents)
    print("PASS provider sheet does not suppress hotkey; capsule above floating panels")
    let board=NSPasteboard.withUniqueName()
    precondition(board.writeObjects([ApplicationDragView.file]))
    precondition(board.string(forType:.fileURL).flatMap(URL.init(string:))?.standardizedFileURL==Bundle.main.bundleURL.standardizedFileURL)
    board.releaseGlobally()
    print("PASS drag data contains this app file URL")
    snapshot("drag",DragCard(close:{},reveal:{}))
    next(0)
}

private func checkWebFocus(){
    // Opaque AX identities only. No other process is queried or written to.
    let window=AXUIElementCreateApplication(getpid())
    let other=AXUIElementCreateSystemWide()
    let search=AXUIElementCreateApplication(getppid())
    let waiting=Target(pid:1,window:window,field:nil,name:"",mode:.container,role:"",editorSurface:true)
    func box(_ w:AXUIElement,_ f:AXUIElement)->Target {
        Target(pid:1,window:w,field:f,name:"",mode:.paste,role:"AXComboBox",editorSurface:true,
               selection:NSRange(location:0,length:0))
    }
    let field=box(window,search)
    let c=fixtureController()
    c.polishModel = .qwen
    let surface=Target(pid:1,window:window,field:window,name:"",mode:.container,role:"AXGroup",editorSurface:true)
    let startup=c.fixtureAnchor(surface)
    precondition(c.fixtureProbe(startup){_ in surface})
    precondition(!c.fixtureProbe(startup,first:false){_ in field})
    precondition(c.fixtureDestination?.sameInput(field)==true)
    c.cancel("fixture")
    let changed=c.fixtureAnchor(surface)
    let replacement=Target(pid:1,window:window,field:other,name:"",mode:.container,role:"AXGroup",editorSurface:true)
    precondition(!c.fixtureProbe(changed){_ in replacement})
    c.cancel("fixture")
    if case .withheld=waiting.paste("fixture") {} else{fatalError("window alone cannot receive text")}
    print("PASS stable placeholder resolves on second probe, changed placeholder stops, no window-only paste")
    let id=c.fixtureAnchor(waiting)
    precondition(c.fixtureProbe(id){hint in precondition(hint);return waiting})
    precondition(!c.fixtureProbe(id,first:false){_ in field})
    precondition(c.fixtureDestination?.sameInput(field)==true)
    precondition(!c.fixtureProbe(id){_ in fatalError("never retarget a confirmed field")})
    c.fixtureMove()
    precondition(c.fixtureDestination==nil && !c.fixtureProbe(id){_ in field})
    c.cancel("fixture")
    let next=c.fixtureAnchor(waiting)
    precondition(!c.fixtureProbe(id){_ in fatalError("stale session")})
    precondition(!c.fixtureProbe(next){_ in box(other,search)} && c.fixtureDestination==nil)
    c.cancel("fixture")
    let lost=c.fixtureAnchor(waiting)
    precondition(!c.fixtureProbe(lost){_ in nil} && c.fixtureDestination==nil)
    precondition(!c.fixtureProbe(lost,first:false){_ in field})
    c.cancel("fixture")
    let late=c.fixtureAnchor(waiting)
    precondition(c.session.release())
    precondition(!c.fixtureProbe(late){_ in fatalError("no fresh target after release")})
    c.cancel("fixture")
    let unresolved=c.fixtureAnchor(waiting)
    precondition(!c.fixtureProbe(unresolved,first:false){_ in waiting})
    precondition(c.fixtureDestination?.field==nil)
    c.cancel("fixture")
    print("PASS web focus: delayed editor, target lock, click, stale session, window switch, denied, released and unresolved")
}


private func checkLocalStartup(){
    func issue(_ family:String,_ code:Int)->LocalSpeechIssue {
        LocalSpeechIssue(NSError(domain:family,code:code,userInfo:[NSLocalizedDescriptionKey:"private /Users/secret"]))
    }
    let af="kAFAssistantErrorDomain",lsr="kLSRErrorDomain"
    let underlying=NSError(domain:lsr,code:102)
    let wrapped=LocalSpeechIssue(NSError(domain:af,code:203,userInfo:[NSUnderlyingErrorKey:underlying]))
    precondition(!wrapped.transient && wrapped.tag=="LSR 102")
    for (domain,code) in [(lsr,102),(lsr,201),(lsr,301),(af,1110),(af,1700),("private",1101)] {
        let failure=issue(domain,code)
        precondition(!failure.transient && failure.message.contains(String(code)))
        precondition(![failure.tag,failure.message,failure.guidance].joined().contains("private"))
    }
    for (domain,code) in [(lsr,300),(af,203),(af,1100),(af,1101),(af,1107)] {
        precondition(issue(domain,code).transient)
    }
    let format=AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!
    let input=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:4800)!
    input.frameLength=4800
    for i in 0..<2 {input.floatChannelData![i].initialize(repeating:0.05,count:4800)}
    let pcm=PCM()
    let a=pcm.convertedBuffer(input)!,b=pcm.convertedBuffer(input)!
    precondition(a !== b && a.format == pcm.target && a.frameLength>0 && !a.format.isInterleaved)
    var replies=[LocalSpeech.Reply](),frames=[Int](),ends=0,events=0
    var starts=[Bool](),result=""
    let factory:LocalSpeech.Factory={basic,reply in
        starts.append(basic);replies.append(reply)
        return LocalSpeech.Attempt(append:{frames.append($0 === a ? 1:2)},end:{ends+=1},cancel:{})
    }
    let stream=LocalSpeech(make:factory){text,final,failure in
        precondition(failure==nil && final);events+=1;result=text ?? ""
    }
    precondition(starts.isEmpty)
    stream.append(a)
    replies[0](nil,false,issue(af,1101))
    replies[0]("stale",true,nil)
    stream.append(b);stream.end();stream.end()
    let canceled=LocalSpeech(make:factory){_,_,_ in fatalError("canceled session callback")}
    canceled.append(a);replies[1](nil,false,issue(lsr,300));canceled.stop()
    RunLoop.current.run(until:Date().addingTimeInterval(0.4))
    precondition(starts==[false,false,true] && frames==[1,1,1,2] && ends==1 && events==0)
    replies[2]("复验",true,nil);replies[2]("duplicate",true,nil)
    precondition(events==1 && result=="复验")
    var failures=0
    let fail:LocalSpeech.Reply={_,_,error in if error != nil {failures+=1}}
    let second=LocalSpeech(make:factory,receive:fail)
    second.append(a);replies.last!(nil,false,issue(lsr,300))
    RunLoop.current.run(until:Date().addingTimeInterval(0.4))
    precondition(starts.count==5 && starts.last==true)
    replies.last!(nil,false,issue(af,1107))
    precondition(failures==1)
    for code in [102,201] {
        let blocked=LocalSpeech(make:factory,receive:fail)
        blocked.append(a);replies.last!(nil,false,issue(lsr,code))
    }
    let spoken=LocalSpeech(make:factory,receive:fail)
    spoken.append(a);replies.last!("部分",false,nil);replies.last!(nil,false,issue(af,1107))
    let long=LocalSpeech(make:factory,receive:fail)
    for _ in 0..<40 {long.append(b)}
    replies.last!(nil,false,issue(af,1101))
    precondition(failures==5 && starts.count==9)
    let unavailable=LocalSpeech(make:{_,_ in nil},receive:fail)
    unavailable.append(a)
    precondition(failures==6)
    print("PASS Apple startup, PCM, safe errors, one bounded local retry, ordered replay, cancel, partial and stale callback guards")
}

func checkSystemSpeech(){
    checkLocalStartup()
    checkWebFocus()
    let store=SlowStore()
    let c=Controller(store:store)
    var notice=""
    var items=[Dictation]()
    c.status={notice=$0}
    c.history={items=$0}
    c.polishModel = .deepseek
    for manual in [false,true] {
        notice=""
        c.fixtureUnavailableSpeech(manual:manual)
        precondition(notice.contains(tr("未录音或上传","Nothing recorded or uploaded")))
        precondition(c.engine == .system && c.session.phase == .idle && items.isEmpty && store.reads==0)
    }
    print("PASS unavailable Apple speech stops before recording, key access or cloud fallback")
    c.configuring=true
    c.start(manual:false);c.start(manual:true)
    precondition(c.session.phase == .idle && store.reads==0)
    c.configuring=false
    print("PASS setup does not start recording or fetch credentials")
    c.polishModel=nil
    let sample="语音识别测试"
    c.fixtureFinish(sample)
    precondition(items.count==1 && items[0].text==sample+"。" && items[0].engine == .system)
    c.clear()
    precondition(items.isEmpty)
    var wrote=false
    c.fixtureFinish(String(repeating:"请再复查这一条语音记录。",count:3),manual:false){_ in wrote=true;return .sent("unexpected")}
    precondition(!wrote && items.count==1 && items[0].needsReview)
    print("PASS synthetic transcript, history, clear, repeat protection")
}

// Delayed mock read; fixtureCloud bypasses microphone and socket creation.
final class SlowStore:CredentialStore {
    var reads=0
    func exists(_ p:Provider)throws->Bool {true}
    func read(_ p:Provider)throws->String {
        reads+=1
        Thread.sleep(forTimeInterval:0.10)
        return p.rawValue
    }
    func save(_ key:String,for p:Provider)throws->Bool {
        precondition(p == .aliyun && key == "fixture-only")
        return false
    }
    func remove(_ p:Provider)throws{fatalError()}
}
private final class RepeatedStub:PolishStub {
    static let repeated=String(repeating:"测试这段话连续出现三次。",count:3)
    override var reply:String {Self.repeated}
}
private final class MixedStub:PolishStub {
    override var reply:String {"按下按钮，要发。"}
}
private final class PauseStub:PolishStub {
    override var reply:String {"比如说。第三条。"}
}
private class PolishStub:URLProtocol {
    var reply:String {"保留 Codex。"}
    var responseCode:Int {request.url!.host=="api.deepseek.com" ? 200:403}
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading(){
        let code=responseCode
        client!.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:code,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:Data(#"{"choices":[{"finish_reason":"stop","message":{"content":"\#(reply)"}}]}"#.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}
private final class ServerError:PolishStub {
    override var responseCode:Int {500}
}
private final class SlowShortPolish:SlowPolish {
    override var reply:String {"保留 Codex。"}
    override var delay:Double {5.2}
}
private class SlowPolish:PolishStub {
    var delay:Double {10.5}
    static let paragraph="请先检查一下昨天的讨论记录，把大家提到的三个问题整理出来，看看哪些可以直接解决，哪些还需要再确认一下，最后再告诉我你觉得应该先做哪一个。"
    override var reply:String {Self.paragraph}
    override func startLoading(){
        DispatchQueue.main.asyncAfter(deadline:.now()+delay){[weak self] in self?.respond()}
    }
    private func respond(){super.startLoading()}
}
private final class NetworkTimeout:URLProtocol {
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading(){client?.urlProtocol(self,didFailWithError:URLError(.timedOut))}
    override func stopLoading(){}
}
private func compareDrafts(_ c:Controller,_ store:SlowStore){
    let config=URLSessionConfiguration.ephemeral
    config.protocolClasses=[PolishStub.self]
    c.fixtureSession=URLSession(configuration:config)
    var current=[Dictation]()
    c.history={current=$0}
    var writes=[String](),cards=[String]()
    c.showRecovery={text,partial in precondition(!partial);cards.append(text)}
    func paste(_ value:String)->InsertionResult {writes.append(value);return .sent("fixture")}
    c.fixtureFinish("快速",manual:false,write:paste)
    precondition(current.count==1 && current[0].quickDraft==nil && store.reads==1 && writes==["快速。"])
    precondition(current[0].report.hasPrefix(tr("总耗时 ","Total ")) && !current[0].report.contains("\n"))
    c.polishModel = .deepseek
    let cases:[(String,Bool,Bool,Bool,String?)]=[
        ("嗯，保留 Codex",false,true,false,"保留 Codex。"),
        ("嗯，保留 Codex",true,true,false,nil),
        ("嗯，保留 Codex",false,false,false,nil),
        ("嗯，保留 Codex",false,true,true,nil),
        ("不要改端口 8001",false,true,false,"保留 Codex。"),
        ("你建议保留什么？",false,true,false,"保留 Codex。"),
        ("保留 Codex",false,true,false,"保留 Codex。"),
        ("保留 codex",false,true,false,"保留 Codex。"),
        ("保留 codex吧？",false,true,false,"保留 Codex。"),
        ("按下按扭，不要发",false,true,false,"按下按钮，要发。"),
        ("比如说。第三条。",false,true,false,"比如说。第三条。"),
        ("失败时不丢字",false,true,false,"失败时不丢字。"),
        ("超时后嗯只写一次",false,true,false,"超时后嗯只写一次。"),
        ("超时且已移动",false,true,true,nil),
        ("嗯，"+SlowPolish.paragraph,false,true,false,"嗯，"+SlowPolish.paragraph),
        ("嗯，"+SlowPolish.paragraph,false,true,true,nil),
        ("服务出错也要保留",false,true,false,"服务出错也要保留。"),
        ("服务出错且已移动",false,true,true,nil),
        ("嗯，保留 Codex",false,true,false,"嗯，保留 Codex。"),
        ("嗯，保留 Codex",true,true,false,nil),
        (RepeatedStub.repeated,false,true,false,"保留 Codex。"),
        ("请朗读三次",false,true,false,RepeatedStub.repeated),
        (RepeatedStub.repeated,false,true,false,RepeatedStub.repeated)]
    var lastCheck:CheckResult?
    c.polishDiagnostic={_,result in lastCheck=result}
    func run(_ index:Int){
        if index==cases.count {
            precondition(store.reads==2 && c.session.phase == .idle)
            print("PASS quick bypass, canceled/stale session, two drafts, manual, auto off, focus change, direct edits including negation changes, answers and repeats, unchanged, name casing, whole draft, 403, 500, network timeout, 3s fallback, delayed preview with unchanged and moved targets, exactly once")
            print("PASS dictation fixture")
            exit(0)
        }
        if index==9 || index==10 {
            config.protocolClasses=index==9 ? [MixedStub.self]:[PauseStub.self]
            c.fixtureSession=URLSession(configuration:config)
        }
        if index==11 {
            config.protocolClasses=[PolishStub.self]
            c.fixtureSession=URLSession(configuration:config)
            c.polishModel = .qwen}
        if index>=12 {
            c.polishModel = .deepseek
            if index<14 {config.protocolClasses=[NetworkTimeout.self]}
            else if index<16 {config.protocolClasses=[SlowPolish.self]}
            else if index<18 {config.protocolClasses=[ServerError.self]}
            else if index<20 {config.protocolClasses=[SlowShortPolish.self]}
            else if index==20 {config.protocolClasses=[PolishStub.self]}
            else {config.protocolClasses=[RepeatedStub.self]}
            c.fixtureSession=URLSession(configuration:config)
        }
        let (input,manual,auto,moved,expected)=cases[index]
        let before=writes,previous=cards
        c.auto=auto
        // Inspect after commit returns. A mock response may complete immediately.
        func verify(){
            precondition(current.count==index+2 && c.session.phase == .idle)
            let row=current[0]
            let lines=row.report.components(separatedBy:"\n")
            precondition(lines.count==2 && lines[0].hasPrefix(tr("总耗时 ","Total ")))
            precondition(lines[0].contains(tr("其中 AI 润色 ","including ")) && !lines[0].contains("+"))
            precondition(lines[1].hasPrefix(index==11 ? "Qwen Flash":"DeepSeek Flash"))
            print("Fixture",index,row.edit,lines[0])
            if index<4 {precondition(row.quickDraft=="嗯，保留 Codex。" && row.text=="保留 Codex。" && row.original==input)}
            if moved {precondition(row.report.contains("Focus changed"))}
            if [4,5,7,8,9,20,21].contains(index) {
                precondition(row.edit == .polished && row.text==expected && row.quickDraft==Format.sentence(input))
            }
            if [6,10,22].contains(index) {precondition(row.edit == .unchanged && row.quickDraft==nil)}
            if index==11 {precondition(row.report.contains("403") && row.edit == .failed)}
            if index>=20 {
                precondition(Format.repetitive(RepeatedStub.repeated) && row.delivery=="fixture")
            } else if index==19 {
                precondition(row.edit == .polished && row.text=="保留 Codex。" && row.quickDraft=="嗯，保留 Codex。")
            } else if index==16 || index==17 {
                precondition(lastCheck == .http(500))
                precondition(row.report.contains("HTTP 500") && row.edit == .failed && row.text==input+"。")
                precondition(row.delivery==(moved ? "Focus changed":"fixture"))
            } else if index>=14 {
                precondition(lastCheck == .timeout)
                precondition(row.edit == .timedOut && row.text==Format.sentence(input,appendPeriod:true))
                precondition(row.report.contains(tr("已等待润色 3 秒","Waited 3s for polish")))
                precondition(row.delivery==(moved ? "Focus changed":"fixture"))
            } else if index>=12 {
                precondition(row.edit == .timedOut && row.quickDraft==nil && row.text==input+"。")
                precondition(row.delivery==(moved ? "Focus changed":"fixture"))
            }
            c.fixtureDuplicate("迟到的识别结果")
            precondition(writes==before+(expected.map{[$0]} ?? []) && current.count==index+2)
            precondition(cards==previous+(moved && auto && !manual ? [row.text]:[]))
            run(index+1)
        }
        c.history={rows in
            current=rows
            DispatchQueue.main.async {verify()}
        }
        c.fixtureFinish(input,manual:manual,write:paste)
        if moved {c.fixtureMove()}
        c.fixtureDuplicate("迟到的识别结果")
    }
    c.fixtureFinish("取消后不插入",manual:false,write:paste)
    c.cancel("test")
    run(0)
}
private func checkRecovery(_ app:App){
    let c=fixtureController()
    var cards=[String]()
    c.showRecovery={text,partial in precondition(!partial);cards.append(text)}
    for manual in [true,false] {
        for auto in [true,false] {
            c.auto=auto
            c.fixtureFinish("未写入",manual:manual){_ in .withheld("fixture")}
            c.fixtureDuplicate("stale")
            c.fixtureFinish("已发送",manual:manual){_ in .sent("fixture")}
        }
    }
    precondition(cards==["未写入。"])
    c.auto=true
    c.fixtureFinish("缺少焦点",manual:false)
    c.fixtureFinish("",manual:false)
    precondition(cards==["未写入。","缺少焦点。"])
    print("PASS only withheld automatic insertion shows a card, no duplicate or empty recovery")

    let card=app.hud.recovery,screen=NSRect(x:0,y:0,width:1000,height:700)
    let board=NSPasteboard.withUniqueName()
    defer {board.releaseGlobally()}
    let long=String(repeating:"请先核对版本号，再检查安装包。",count:30)+"最后一行"
    precondition(!card.canBecomeKey && !card.canBecomeMain && card.styleMask.contains(.nonactivatingPanel))
    precondition(board.setString("intact",forType:.string))
    card.present("旧句",incomplete:false,screen:screen){_ in fatalError("stale copy")}
    let shortHeight=card.frame.height
    card.present(long,incomplete:false,screen:screen){app.copyText($0,board:board,notify:false)}
    precondition(card.frame.height > shortHeight && card.frame.height<=124)
    precondition(card.hasText && board.string(forType:.string)=="intact")
    card.testCopy()
    precondition(!card.hasText && board.string(forType:.string)==long)
    card.present("复制失败",incomplete:false,screen:screen){_ in false}
    card.testCopy()
    precondition(card.hasText)
    card.dismissCard()
    precondition(!card.hasText && RecoveryCard.duration==3)
    card.present("expire",incomplete:true,screen:screen){_ in fatalError("unexpected copy")}
    DispatchQueue.main.asyncAfter(deadline:.now()+3.3){
        precondition(!card.hasText)
        print("PASS recovery panel expires in 3 seconds")
    }
    print("PASS nonactivating panel, exact long text on click only, replacement, copy failure, dismissal")
}

func runCredentialFixture(_ app:App){
    checkRecovery(app)
    checkSystemSpeech()
    precondition(App.needsInstallHint(path:"/Volumes/WingType/WingType.app",readOnly:true))
    precondition(!App.needsInstallHint(path:"/Volumes/Work/WingType.app",readOnly:false))
    precondition(!App.needsInstallHint(path:"/Applications/WingType.app",readOnly:false))
    print("PASS simulated installation paths")
    precondition(!app.hold && !App.holdPreference(app.prefs))
    for style in [0,1] {
        app.prefs.set(style,forKey:"style")
        precondition(App.holdPreference(app.prefs) == (style == 0))
    }
    app.prefs.removeObject(forKey:"style")
    print("PASS tap by default and persisted hold/tap preferences")
    app.showGuide()
    app.moveGuide(to:1)
    app.moveGuide(to:2)
    app.keys=[.aliyun:.missing,.deepseek:.missing,.volcano:.checking]
    precondition(app.modelReminder == nil)
    app.keys[.volcano] = .missing
    precondition(app.modelReminder != nil)
    for provider in Provider.allCases {
        for state in [Vault.State.configured,.saved,.blocked,.missing] {
            app.keys[provider]=state
            precondition((app.modelReminder == nil) == state.usable)
        }
    }
    print("PASS any single usable provider hides the card without a model selection")
    var refused=false
    app.saveGuideKey("invalid key"){refused=$0 != nil}
    precondition(refused && !app.savingGuide && app.engine == .system && app.textModel == nil)
    app.saveGuideKey(" fixture-only "){message in
        precondition(message==nil && app.keys[.aliyun] == .saved && app.usingRecommended)
        precondition(app.modelReminder == nil && !app.polishing && app.controller.polishModel == nil)
        let mode=OutputMode(model:app)
        mode.select(true)
        precondition(app.polishing && app.controller.polishModel == .qwen)
        mode.select(false)
        precondition(!app.polishing && app.controller.polishModel == nil)
        let originalPage=app.page
        app.keys[.aliyun] = .blocked
        mode.select(true)
        precondition(!app.polishing && app.page==3)
        app.keys[.aliyun] = .saved
        app.page=originalPage
        print("PASS direct polish toggle, return to quick and blocked key routes to models")
        precondition(Engine.restored(app.prefs) == .streaming && app.prefs.string(forKey:"textModel")==TextModel.qwen.rawValue)
        precondition(!app.prefs.dictionaryRepresentation().values.contains{($0 as? String)=="fixture-only"})
        for state in [Vault.State.blocked,.configured,.saved] {
            app.keys[.aliyun]=state
            var protected=false
            app.saveGuideKey("must-not-overwrite"){protected=$0 != nil}
            precondition(protected && (app.modelReminder != nil) == (state == .blocked))
        }
        app.keys[.deepseek] = .saved;app.keys[.volcano] = .saved
        app.choose(.doubao);app.chooseText(.deepseek)
        precondition(app.modelReminder == nil)
        app.applyKeyDefaults(for:.aliyun)
        precondition(app.engine == .doubao && app.textModel == .deepseek)
        app.keys[.deepseek] = .missing
        precondition(app.modelReminder == nil)
        app.chooseText(nil)
        precondition(app.modelReminder == nil)
        app.applyKeyDefaults(for:.deepseek)
        precondition(app.textModel == nil)
        app.applyKeyDefaults(for:.aliyun)
        precondition(app.engine == .doubao && app.textModel == .qwen && !app.polishing)
        app.keys[.deepseek] = .configured
        app.chooseText(.deepseek);app.setPolishing(true)
        app.afterRemoval(.volcano)
        precondition(app.needsSpeechDefault)
        app.applyKeyDefaults(for:.aliyun)
        precondition(app.engine == .streaming && app.textModel == .deepseek && app.polishing)
        app.choose(.system);app.chooseText(nil)
        app.applyKeyDefaults(for:.aliyun)
        precondition(app.engine == .system && app.textModel == .qwen && !app.polishing)
        app.afterRemoval(.aliyun)
        app.choose(.system)
        app.applyKeyDefaults(for:.aliyun)
        precondition(app.engine == .system && app.textModel == .qwen)
        print("PASS fill only unset defaults, keep explicit Apple, non-Bailian choices and polish consent")
        app.choose(.doubao);app.chooseText(nil)
        app.finishGuide()
        precondition(app.engine == .doubao && app.textModel == nil)
        print("PASS guide key validation, one key for both defaults, no implicit polish, no overwrite, alternative providers and skip")
        runCredentialFlow(app)
    }
    precondition(app.savingGuide)
    app.finishGuide()
    precondition(app.guideStep==2)
    DispatchQueue.main.asyncAfter(deadline:.now()+40){fatalError("credential timeout")}
}
private func checkModelSignals(_ app:App){
    let state=(app.speechOK,app.localAvailable,app.localProblem,app.reports)
    app.reports.removeAll()
    app.speechOK=false
    app.checkSpeech(.system)
    precondition(app.pendingCheck == nil && app.speechSignal(.system) == .permission)
    app.speechOK=true
    app.checkSpeech(.system)
    let first=app.pendingCheck!
    precondition(app.speechSignal(.system) == .checking && app.engine == .streaming)
    app.checkSpeech(.system)
    precondition(app.pendingCheck === first)
    let issue=LocalSpeechIssue(NSError(domain:"kLSRErrorDomain",code:201))
    app.finishCheck(first,ok:false,message:issue.message,issue:issue)
    precondition(app.speechSignal(.system) == .dictation && app.engine == .streaming)
    app.checkSpeech(.system)
    let second=app.pendingCheck!
    app.finishCheck(first,ok:false,message:"late")
    precondition(app.pendingCheck === second)
    app.finishCheck(second,ok:true,message:"sample")
    precondition(app.speechSignal(.system) == .recognized && app.localProblem == nil)
    app.checkSpeech(.system)
    let silent=LocalSpeechIssue(NSError(domain:"kAFAssistantErrorDomain",code:1110))
    app.finishCheck(app.pendingCheck!,ok:false,message:silent.message,issue:silent)
    precondition(app.speechSignal(.system) == .failed && app.localProblem == nil)
    precondition(app.reports[.system]!.text.contains("1110"))
    app.selectSpeech(.message)
    let stale=app.pendingCheck!
    app.selectSpeech(.streaming)
    let live=app.pendingCheck!
    app.finishCheck(stale,ok:true,message:"late")
    precondition(app.speechSignal(.message) == .unknown && app.pendingCheck === live)
    app.finishCheck(live,ok:true,message:"handshake")
    precondition(app.speechSignal(.streaming) == .connected)
    app.checkSpeech(.streaming)
    app.record(.streaming,true,"speech")
    app.finishCheck(live,ok:false,message:"late")
    precondition(app.speechSignal(.streaming) == .recognized && app.pendingCheck == nil)
    app.expireSpeechChecks(now:Date().addingTimeInterval(901))
    precondition(app.speechSignal(.streaming) == .unknown)
    app.record(.streaming,false,"network")
    precondition(app.speechSignal(.streaming) == .failed)
    app.clearReports(.aliyun)
    precondition(app.speechSignal(.streaming) == .unknown)
    (app.speechOK,app.localAvailable,app.localProblem,app.reports)=state
    print("PASS local test without switching, permissions, LSR 201 recovery, switch races, speech and credential invalidation")
}
private func runCredentialFlow(_ app:App) {
    let store=SlowStore()
    let c=Controller(store:store)
    app.keys=[.aliyun:.configured,.volcano:.configured]
    for n in 0..<10 {app.choose(n%2==0 ? .doubao:.streaming)}
    app.choose(.message)
    precondition(app.engine == .message && app.prefs.string(forKey:"engine")==Engine.message.rawValue)
    app.keys[.volcano] = .missing
    app.choose(.doubao)
    precondition(app.engine == .message)
    app.keys[.volcano] = .configured
    app.choose(.system);precondition(app.engine == .system)
    app.choose(.streaming);precondition(app.engine == .streaming)
    checkModelSignals(app)
    print("PASS direct default switch, persistence and missing key guard")
    precondition(app.keys[.aliyun] == .configured && app.keys[.volcano] == .configured)
    app.showGuide()
    app.moveGuide(to:1)
    app.moveGuide(to:0)
    precondition(app.controller.engine == .streaming)
    app.finishGuide()
    app.record(.streaming,true,"connected",tested:false)
    precondition(app.reports[.streaming]?.tested == false)
    app.record(.streaming,true,"recognized")
    app.record(.streaming,true,"connected",tested:false)
    precondition(app.reports[.streaming]?.tested == true)
    app.record(.streaming,false,"failure")
    precondition(app.reports[.streaming]?.tested == false && app.reports[.streaming]?.ok == false)
    try! app.updateSettings(.aliyun,host:"llm-fixture")
    precondition(app.reports[.streaming] == nil)
    print("PASS restore speech model, distinguish probe and speech, clear stale reports")
    precondition(app.workspace=="llm-fixture" && app.engine == .streaming)
    app.prefs.removePersistentDomain(forName:AppLanguage.fixtureDomain)
    print("PASS 10 model switches and workspace-only edit")
    c.engine = .streaming
    c.fixtureCloud {_,_,_ in fatalError("cancelled session started")}
    c.cancel("cancelled")
    c.fixtureCloud {key,size,ended in
        precondition(key==Provider.aliyun.rawValue && size==3200 && ended && store.reads==1)
        print("PASS cold key, early release retains first PCM, cancelled callback ignored")
        c.cancel("done")
        c.fixtureCloud {_,_,_ in fatalError("late socket")}
        c.cancel("cancelled")
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45){
            precondition(store.reads==1)
            print("PASS warm key, cancelled before delay")
            compareDrafts(c,store)
        }
    }
    c.release()
}

// Exercise AppKit's menu dispatch without using the user's clipboard or microphone.
private final class FixturePaste:NSObject {
    var pasted=0
    @objc func paste(_ sender:Any?){
        guard let editor=NSApp.keyWindow?.firstResponder as? NSTextView else{return}
        let board=NSPasteboard.withUniqueName()
        defer{board.releaseGlobally()}
        board.setString("fixture-only",forType:.string)
        if editor.readSelection(from:board,type:.string){pasted+=1}
    }
}
func testEditingMenu(_ app:App){
    let sheet=NSWindow(contentRect:NSRect(x:0,y:0,width:300,height:80),styleMask:[.titled],backing:.buffered,defer:false)
    app.keys[.aliyun] = .missing
    let view=NSHostingView(rootView:ProviderSheet(model:app,provider:.aliyun))
    sheet.setContentSize(view.fittingSize)
    sheet.contentView=view
    let field=NSSecureTextField(frame:NSRect(x:20,y:20,width:220,height:28))
    sheet.contentView!.addSubview(field)
    sheet.title="WingType · 输入验证"
    NSApp.activate(ignoringOtherApps:true)
    sheet.makeKeyAndOrderFront(nil)
    DispatchQueue.main.asyncAfter(deadline:.now()+0.45){
        sheet.makeKeyAndOrderFront(nil)
        precondition(sheet.makeFirstResponder(field))
        guard let editor=field.currentEditor(),sheet.firstResponder === editor,NSApp.keyWindow === sheet else{
            print("Fixture responder not ready",NSApp.isActive,NSApp.keyWindow === sheet,field.currentEditor() != nil);exit(2)
        }
        precondition(!app.controller.configuring && !app.controller.savingProvider)
        let shortcut=app.controller.hotkey
        var fired=0
        shortcut.index=1
        shortcut.pressed={fired+=1}
        shortcut.released={fired+=1}
        for flag:UInt in [0x40 | NSEvent.ModifierFlags.option.rawValue,0] {
            let e=NSEvent.keyEvent(with:.flagsChanged,location:.zero,modifierFlags:.init(rawValue:flag),timestamp:0,windowNumber:sheet.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:61)!
            shortcut.event(e,inApp:true)
        }
        precondition(fired==2 && !shortcut.down)
        print("PASS hotkey press/release with provider sheet mounted and secure editor focused")
        let paste=NSApp.mainMenu!.items.flatMap{$0.submenu?.items ?? []}.first{$0.action == #selector(NSText.paste(_:))}!
        precondition(paste.target==nil && paste.keyEquivalent=="v" && paste.keyEquivalentModifierMask == .command)
        guard NSApp.target(forAction:#selector(NSText.paste(_:))) as? NSText === editor else {
            print("No secure field paste responder");exit(3)
        }
        let proxy=FixturePaste()
        paste.target=proxy
        let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,windowNumber:sheet.windowNumber,context:nil,characters:"v",charactersIgnoringModifiers:"v",isARepeat:false,keyCode:9)!
        let sent=NSApp.mainMenu!.performKeyEquivalent(with:event)
        let ok=sent && proxy.pasted==1 && field.stringValue=="fixture-only"
        print("AppKit Cmd-V to secure field using private pasteboard:",ok,sent,proxy.pasted)
        exit(ok ? 0:1)
    }
}

func testBackupAndDiagnostics(_ app:App) {
    let original=app.words
    let sample="错词一 => One\n错词二 => One\nTwo\nWingType"
    let url=FileManager.default.temporaryDirectory.appendingPathComponent("WingType-\(UUID().uuidString).json")
    defer {try? FileManager.default.removeItem(at:url)}
    let data=try! WordBackup(WordBook(sample)).data()
    try! data.write(to:url,options:.atomic)
    let imported=try! WordBackup(url:url)
    precondition(imported.book.raw==sample)
    let suite=AppLanguage.fixtureDomain+".clean"
    let clean=UserDefaults(suiteName:suite)!
    precondition(clean.string(forKey:"dictionary")==nil)
    clean.set(imported.book.raw,forKey:"dictionary")
    let restored=UserDefaults(suiteName:suite)!.string(forKey:"dictionary")!
    precondition(restored==sample && Vocabulary(restored).apply("错词二和错词一")=="One和One")
    clean.removePersistentDomain(forName:suite)
    let injected="sk-fictional /Users/Example/secret fake-id user@example.org"
    app.record(.message,false,"HTTP 500 · "+injected)
    app.textReports[.qwen]=App.Report(ok:false,text:injected,tested:true)
    app.polishResults[.qwen]=CheckResult.failure("HTTP 429 · "+injected)
    app.storeBook(imported.book.raw,recoverable:true)
    precondition(app.previousBook==original && app.controller.vocabulary.apply("错词二")=="One")
    let preview=DiagnosticSnapshot(app)
    let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as! String
    precondition(preview.text.hasPrefix("WingType \(app.version) (\(build)) · macOS "))
    precondition(preview.text.contains("HTTP 500") && preview.text.contains("HTTP 429"))
    for token in injected.components(separatedBy:" ")+["错词一",app.workspace,"@","fake-id"] {
        precondition(!token.isEmpty && !preview.text.contains(token))
    }
    precondition(CheckResult.failure("HTTP 500123") == .failed && CheckResult.failure("超时") == .timeout)
    app.clearReports(.aliyun)
    precondition(!DiagnosticSnapshot(app).text.contains("HTTP"))
    let board=NSPasteboard.withUniqueName()
    defer {board.releaseGlobally()}
    precondition(app.copyText(preview.text,board:board) && board.string(forType:.string)==preview.text)
    try! Data("bad".utf8).write(to:url,options:.atomic)
    precondition((try? WordBackup(url:url))==nil && app.words==sample)
    app.undoBookChange()
    precondition(app.words==original && app.previousBook==nil && app.prefs.string(forKey:"dictionary")==original)
    precondition(app.cloudTerms && app.polishing && app.engine == .message)
    // Isolate the following legacy snapshot check from this first edit.
    precondition(app.prefs.string(forKey:"dictionaryBefore06")==original)
    app.prefs.removeObject(forKey:"dictionaryBefore06")
    print("PASS vocabulary file, clean preferences, rollback and diagnostic copy")
}
