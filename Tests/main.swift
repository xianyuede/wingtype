import Foundation
func check(_ test:Bool,_ message:String){
    if !test {fatalError(message)}
    print("OK "+message)
}
check(Format.paragraph("  我想\n  做一个\n\n工具,不用换行。 ") == "我想做一个工具，不用换行。","single paragraph")
check(Format.paragraph("Swift-Package\nWingType 0.1.0   003 先别发，\n等一下。") == "Swift-Package WingType 0.1.0 003 先别发，等一下。","technical terms and negation")
check(Format.paragraph(" \n  ") == "","empty")
var s=Session()
let first=s.begin()!
check(s.begin()==nil,"busy")
check(s.release() && !s.release(),"single release")
s.stop()
check(!s.valid(first),"late completion")
let next=s.begin()!
check(!s.valid(first) && s.valid(next),"new session")
check(Format.repetitive(String(repeating:"这是要用来测试重复检测的一句话。",count:3)),"hold anomalous repeats")
check(!Format.repetitive("我说了两次，等一下，等一下，先别发出去。"),"allow ordinary repetition")
let vocab=Vocabulary("WingType\n扣得 => old\n扣得克斯 => Codex\nCodex => Test\nAI => Agent\n. => 。")
check(vocab.apply("扣得克斯 AI openAI.") == "Codex Agent openAI。","literal, longest match, no cascading")
check(vocab.words.contains("WingType"),"vocabulary prompts")
check(Wire.host("")?.host=="dashscope.aliyuncs.com","default host without workspace")
check(Wire.host("llm-abc")?.host=="llm-abc.cn-beijing.maas.aliyuncs.com","workspace ID")
check(Wire.normalize(" https://llm-test.cn-beijing.maas.aliyuncs.com/ ")=="llm-test","normalize host")
for bad in ["1234567","foo","llm-xyz.evil.com","llm-abc@evil.com","llm-yyy?user","llm-abc.cn-beijing.maas.aliyuncs.com.bad","llm-abc\nother","sk-demo"] {
    check(Wire.host(bad)==nil,"reject untrusted host")
}
let suite="studio.xianyue.wingtype.tests."+UUID().uuidString
let prefs=UserDefaults(suiteName:suite)!
check(Provider.allCases == [.aliyun,.deepseek,.volcano],"provider display order")
check(Provider.aliyun.models == [.streaming,.message,.aliyun],"Bailian speech display order")
check(Engine.allCases == [.system,.streaming,.message,.aliyun,.doubao],"one on-device and four cloud engines")
check(Engine.restored(prefs) == .system && prefs.object(forKey:"engine")==nil,"fresh install defaults to Apple without masking first setup")
prefs.set("mlx",forKey:"engine")
prefs.set("保留原有词库",forKey:"dictionary")
check(Engine.restored(prefs) == .system && prefs.string(forKey:"engine")=="system","persist retired model migration")
check(Engine.restored(prefs) == .system && prefs.string(forKey:"dictionary")=="保留原有词库","repeat migration preserves vocabulary")
prefs.set("future-id",forKey:"engine")
check(Engine.restored(prefs) == .system && prefs.string(forKey:"engine")=="future-id","unknown ID falls back locally without overwriting")
check((try? Wire.request(.system,workspace:"",key:"fixture",id:"test"))==nil,"Apple cannot construct cloud request")
for model in Engine.allCases {
    prefs.set(model.rawValue,forKey:"engine")
    check(Engine.restored(UserDefaults(suiteName:suite)!)==model && prefs.string(forKey:"engine")==model.rawValue,"restore "+model.title)
}
prefs.removePersistentDomain(forName:suite)
let words=Vocabulary("SwiftUI\n扣得克斯 => Codex\nCodex\nGemini\nsk-unsafe\nhttps://example.org")
for model in Engine.allCases.filter({$0.cloud}) {
    let terms=words.hints(for:model,enabled:true)
    check(terms==["SwiftUI","Codex","Gemini"] && words.hints(for:model,enabled:false).isEmpty,"canonical terms, opt-in "+model.title)
    let r=try Wire.request(model,workspace:"",key:"fixture",id:"test")
    if model == .doubao {
        check(r.url?.host=="openspeech.bytedance.com" && r.value(forHTTPHeaderField:"X-Api-Resource-Id")==model.id && r.value(forHTTPHeaderField:"X-Api-Key")=="fixture","volcano request")
        let packet=try Volcano.start(id:"test",terms:terms)
        check(Array(packet.prefix(8))==[17,17,16,0,0,0,0,1],"volcano header and sequence")
        let obj=try JSONSerialization.jsonObject(with:packet.dropFirst(12)) as! [String:Any]
        let params=obj["request"] as! [String:Any]
        let ctx=(params["corpus"] as! [String:String])["context"]!
        let items=try JSONSerialization.jsonObject(with:Data(ctx.utf8)) as! [String:[[String:String]]]
        check(items["hotwords"]?.compactMap{$0["word"]}==terms,"volcano inline terms")
        let audio=Volcano.packet(kind:2,seq:-3,body:Data([1,2]))
        check(Array(audio)==[17,35,0,0,255,255,255,253,0,0,0,2,1,2],"volcano signed last audio")
        let last=try Volcano.decode(Volcano.packet(kind:9,seq:-3,body:Data(#"{"result":{"text":"好的"}}"#.utf8)))
        check(last.last && last.text=="好的","volcano final")
        for bad in [Data(),Data([17,147,16,0,0,0,0,0]),Data([17,240,16,0,0,0,0,1,0,0,0,0])] {
            check((try? Volcano.decode(bad))==nil,"reject malformed or error frame")
        }
    } else {
        check(r.value(forHTTPHeaderField:"Authorization")=="Bearer fixture","aliyun auth")
        for end in [false,true] {
            let command=try Wire.command(id:"123",finish:end,model:model,terms:end ? []:terms)
            let obj=try JSONSerialization.jsonObject(with:Data(command.utf8)) as! [String:Any]
            let h=obj["header"] as! [String:String]
            check(h["action"]==(end ? "finish-task":"run-task") && h["task_id"]=="123","aliyun command")
            let payload=obj["payload"] as! [String:Any]
            if !end {
                check(payload["model"] as? String==model.rawValue,"model identity")
                let params=payload["parameters"] as! [String:Any]
                if model == .aliyun {check(command.contains("context") && !command.contains("vocabulary"),"Fun ASR context")}
                else {check((params["vocabulary"] as? [String:Int])?["Codex"]==4,"Qwen weights")}
                if model == .message {check(params["disfluency_removal_enabled"] as? Bool==false,"polish off by default")}
            }
        }
    }
}
check(Problem.network(URLError(.badServerResponse),http:401,close:0,stage:"test").contains("401"),"auth error")
for (code,hint) in [(402,tr("余额","balance")),(403,tr("权限","access")),(429,tr("额度","quota"))] {
    let error=NSError(domain:"fixture",code:code,userInfo:[NSLocalizedDescriptionKey:"sk-secret"])
    let report=Problem.network(error,http:code,close:0,stage:"test")
    check(report.contains(String(code)) && report.contains(hint) && !report.contains("secret"),"redacted HTTP \(code) guidance")
}
check(Problem.network(URLError(.cannotFindHost),http:nil,close:0,stage:"test").contains("DNS"),"host error")
check(!Problem.rejected("InvalidApiKey","key=sk-secret").contains("secret"),"no secret in report")
for (code,message,hint) in [
    ("QuotaExceeded","API key has exceeded quota",tr("额度","quota")),
    ("PermissionDenied","No access to this model for API key",tr("权限","access")),
    ("InvalidApiKey","No access to model",tr("密钥","API key")),
    ("TaskFailed","API Key 余额不足",tr("余额","balance")),
    ("TaskFailed","该 Key 对应的模型未开通",tr("权限","access")),
    ("TaskFailed","API key rate limit",tr("并发","concurrency")),
    ("TaskFailed","此密钥的额度已耗尽",tr("额度","quota")),
    ("45000081","",tr("有效语音","No speech"))
] {
    let report=Problem.rejected(code,message+" fixture-private")
    check(report.contains(hint) && !report.contains("fixture-private"),"redacted service guidance "+code)
}
check(!Problem.rejected("fixture-account-123","private").contains("fixture-account"),"reject arbitrary error identifiers")
check(Array(Wire.pcm([-1,0,1]))==[1,128,0,0,255,127],"PCM16")
var parts=Sentences()
parts.accept(["sentence_id":1,"text":"初稿","sentence_end":false])
check(parts.text=="" && parts.draft=="初稿","partial")
parts.accept(["sentence_id":1,"text":"第一句","sentence_end":true])
parts.accept(["sentence_id":1,"text":"第一句","sentence_end":true])
parts.accept(["heartbeat":true,"text":"skip"])
parts.accept(["sentence_id":2,"text":"第二句","sentence_end":true])
check(Format.paragraph(parts.text)=="第一句第二句" && parts.draft.isEmpty,"ordered finals")

import AppKit
let pb=NSPasteboard.withUniqueName()
let marker=NSPasteboard.PasteboardType("studio.xianyue.wingtype.fixture")
pb.setData(Data([5,1,4]),forType:marker)
var sent=""
let issue=Clipboard.transmit("写到光标处",board:pb,valid:{true}) { sent=pb.string(forType:.string) ?? "" }
check(issue==nil && sent=="写到光标处","paste with non-text clipboard")
Clipboard.restore?()
check(pb.data(forType:marker)==Data([5,1,4]),"restore opaque clipboard")
var reads=0
let stale=Clipboard.transmit("stale",board:pb,valid:{reads+=1;return reads==1}){fatalError("stale target")}
check(stale != nil && pb.data(forType:marker)==Data([5,1,4]),"cancel after focus change")
_ = Clipboard.transmit("paste",board:pb,valid:{true}) {pb.clearContents();pb.setString("new",forType:.string)}
Clipboard.restore?()
check(pb.string(forType:.string)=="new","never overwrite later clipboard")
final class DeferredClipboard:NSObject,NSPasteboardItemDataProvider {
    var requests=0
    func pasteboard(_ pasteboard:NSPasteboard?,item:NSPasteboardItem,provideDataForType type:NSPasteboard.PasteboardType){
        requests+=1
        item.setString("synthetic",forType:type)
    }
}
for separate in [false,true] {
    let provider=DeferredClipboard(),first=NSPasteboardItem()
    let last=separate ? NSPasteboardItem():first
    check(first.setDataProvider(provider,forTypes:[.string]),"set deferred text")
    check(last.setData(Data(),forType:.init("org.nspasteboard.ConcealedType")),"append protection marker")
    pb.clearContents()
    check(pb.writeObjects(separate ? [first,last]:[first]),"prepare protected clipboard")
    let count=pb.changeCount,before=provider.requests
    let result=Clipboard.transmit("test",board:pb,valid:{true}){fatalError("protected paste")}
    check(result==Clipboard.unavailable && pb.changeCount==count && provider.requests==before,
          "late protection marker prevents all data requests")
}
pb.releaseGlobally()

let shortcut=Shortcut()
var starts=0,stops=0,aborts=0,moves=0
shortcut.pressed={starts+=1}
shortcut.released={stops+=1}
shortcut.abort={aborts+=1}
shortcut.active={true}
shortcut.moved={moves+=1}
func keyEvent(_ kind:NSEvent.EventType, _ key:UInt16, _ flags:UInt) -> NSEvent {
    NSEvent.keyEvent(with:kind, location:.zero,modifierFlags:.init(rawValue:flags),timestamp:0,windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:key)!
}
for (i,key) in Shortcut.keys.enumerated(){
    shortcut.index=i
    let press=keyEvent(key.2==0 ? .keyDown:.flagsChanged,key.1,key.2)
    shortcut.event(press);shortcut.event(press)
    shortcut.event(keyEvent(key.2==0 ? .keyUp:.flagsChanged,key.1,0))
    check(starts==i+1 && stops==i+1,"single press and release "+key.0)
}
shortcut.event(keyEvent(.keyDown,53,0))
shortcut.event(keyEvent(.keyDown,48,0))
check(aborts==1 && moves==1,"escape and focus change")

let rightCtrl=UInt(0x2000) | NSEvent.ModifierFlags.control.rawValue
var gate=ModifierGate()
check(gate.route(code:62,flags:rightCtrl,index:0) == .press,"reserve solo right Control")
check(gate.route(code:62,flags:rightCtrl,index:0) == .consume,"consume duplicate flag")
check(gate.route(code:62,flags:0,index:0) == .release,"consume paired release")
check(gate.route(code:59,flags:1|NSEvent.ModifierFlags.control.rawValue,index:0) == .pass,"left Control unaffected")
check(gate.route(code:62,flags:rightCtrl|NSEvent.ModifierFlags.command.rawValue,index:0) == .pass,"existing chord unaffected")
check(gate.route(code:62,flags:0,index:0) == .pass,"no orphan release")
_ = gate.route(code:62,flags:rightCtrl,index:0)
check(gate.route(code:56,flags:rightCtrl|NSEvent.ModifierFlags.shift.rawValue,index:0) == .cancel,"pass second modifier, cancel dictation")
check(gate.route(code:62,flags:0,index:0) == .pass,"chord release unaffected")
for (i,key) in Shortcut.keys.enumerated(){
    var g=ModifierGate()
    var recorder=KeyCapture()
    let f=key.2==0
    let press=keyEvent(f ? .keyDown:.flagsChanged,key.1,f ? NSEvent.ModifierFlags.function.rawValue:key.2)
    let release=keyEvent(f ? .keyUp:.flagsChanged,key.1,0)
    check(recorder.handle(press) == .waiting && recorder.candidate==i,"preview "+key.0)
    check(recorder.handle(release) == .saved(i),"commit release "+key.0)
    if f {
        check(g.function(code:key.1,pressed:true,repeatKey:false,flags:NSEvent.ModifierFlags.command.rawValue,index:i) == .pass,"pass chord "+key.0)
        check(g.function(code:key.1,pressed:true,repeatKey:false,flags:NSEvent.ModifierFlags.function.rawValue,index:i) == .press &&
            g.function(code:key.1,pressed:true,repeatKey:true,flags:0,index:i) == .consume &&
            g.function(code:key.1,pressed:false,repeatKey:false,flags:0,index:i) == .release,"pair without repeat "+key.0)
        continue
    }
    check(g.route(code:key.1,flags:key.2,index:i) == .press && g.route(code:key.1,flags:0,index:i) == .release,"consume pair "+key.0)
}
func mode(_ app:String,_ role:String,_ secure:Bool=false,_ enabled:Bool=true,_ surface:Bool=false)->EditorPolicy.Mode{
    EditorPolicy(app).classify(role:role,editable:false,protected:secure,enabled:enabled,hasEditorSurface:surface)
}
for app in ["com.microsoft.VSCode","com.tencent.xinWeChat","com.openai.codex","com.stablyai.orca","com.google.antigravity","org.never-seen-before.writer"]{
    check(mode(app,"AXTextArea") == .paste,"paste in "+app)
    check(mode(app,"AXGroup") == .container && mode(app,"",false,true,true) == .container,"custom view "+app)
    check(mode(app,"AXTextField",true) == .reject && mode(app,"AXGroup",true) == .reject,"protected "+app)
    check(mode(app,"AXButton") == .reject && mode(app,"AXTextArea",false,false) == .reject,"button and disabled "+app)
}
check(mode("com.apple.Notes","AXTextArea") == .paste,"standard text route")
check(mode("com.apple.Terminal","AXTextArea") == .reject,"terminal")
check(mode("org.example","AXGroup") == .container,"unlisted custom editor")
check(mode("org.example","") == .reject,"unknown focus without input capability")
check(mode("com.apple.finder","AXGroup") == .reject,"file view")
check(mode("org.example","AXSecureTextField",false,true,true) == .reject,"secure role")
check(mode("org.example","AXList") == .reject && mode("org.example","AXList",false,true,true) == .container,"ambiguous view requires paste support")
check(mode("org.example","AXMenuItem",false,true,true) == .reject,"menu")
do {
    let app="com.google.Chrome"
    let win=AXUIElementCreateApplication(getpid())
    let focus=AXUIElementCreateApplication(getppid())
    let other=AXUIElementCreateSystemWide()
    func confirmed(_ pid:pid_t?,_ window:AXUIElement?)->Bool {
        Target.verifiedFocus(focus,pid:1,window:win,owner:{_ in pid},parentWindow:{_ in window}) != nil
    }
    check(confirmed(1,win),"system focus anchored to original app and window")
    check(!confirmed(2,win) && !confirmed(nil,win),"reject other or unknown owner")
    check(!confirmed(1,other) && !confirmed(1,nil),"reject other or unknown window")
    for role in ["AXComboBox","AXSearchField","AXTextArea","AXTextField"] {
        check(mode(app,role) == .paste && mode(app,role,true) == .reject &&
              mode(app,role,false,false) == .reject,"web editor protection "+role)
    }
    func box(_ field:AXUIElement?,_ pos:Int=0)->Target {
        Target(pid:1,window:win,field:field,name:"",mode:.paste,role:"AXComboBox",
               editorSurface:true,selection:NSRange(location:pos,length:0))
    }
    check(box(focus).sameInput(box(focus)),"confirmed same search field")
    check(!box(focus).sameInput(box(other)) && !box(focus).sameInput(box(nil)),"reject swapped or missing search field")
    check(!box(focus).sameInput(box(focus,1)),"reject changed search cursor")
}
check(EditorPolicy("org.unseen").classify(role:"custom",editable:true,protected:false,enabled:true) == .paste,"editable custom role")
check(Format.sentence("已经可以上屏  ")=="已经可以上屏。","missing period")
check(Format.sentence("聊聊 WingType")=="聊聊 WingType。","mixed language")
check(Format.sentence("12.8")=="12.8。","decimal inside sentence")
check(Format.sentence("")=="","empty input")
check(Format.sentence("   ")=="","blank input")
check(Format.sentence("file.swift",appendPeriod:false)=="file.swift","optional for literal text")
for mark in ["。","！","？","，","；","：","…","...",".","?","!",",","、","。”"] {
    let original="不要重复"+mark
    check(Format.sentence(original)==original,"preserve "+mark)
}
check(Format.sentence(Format.paragraph("第一段\n第二段"))=="第一段第二段。","one period per dictation")
check(Format.sentence(Vocabulary("扣得克斯 => Codex").apply("使用扣得克斯"))=="使用Codex。","after vocabulary")

let legacyBook=WordBook("Codex\n扣得克斯 => Codex\nGithub\n扣得克斯 => Codex")
check(legacyBook.entries.count==2 && legacyBook.entries[0].aliases==["扣得克斯"],"group legacy aliases")
let mergedBook=WordBook(try legacyBook.updating(WordEntry(term:"codex",aliases:["扣得克斯","扣戴克斯"])))
check(mergedBook.entries[0]==WordEntry(term:"Codex",aliases:["扣得克斯","扣戴克斯"]),"merge spellings without changing canonical form")
check(mergedBook.entries[0].matches("戴克斯") && mergedBook.entries[0].matches("cOD"),"search aliases or spelling")
let updated=try mergedBook.updating(WordEntry(term:"CodeX",aliases:["扣得克斯"]),old:"Codex")
check(WordBook(updated).entries[0].aliases==["扣得克斯"] && Vocabulary(updated).apply("扣得克斯")=="CodeX","edit spelling and remove alias")
check((try? mergedBook.updating(WordEntry(term:"FastAPI",aliases:["扣得克斯"])))==nil,"reject ambiguous correction")
check((try? WordBook("a => b => c").addingPack())==nil,"protect malformed legacy lines")
check((try? WordBook((1...150).map{String($0)}.joined(separator:"\n")).updating(WordEntry(term:"New")))==nil,"no silent truncation")
let packText=try WordBook("").addingPack()
let tech=Vocabulary(packText)
check(tech.words==WordBook.pack && tech.hints(for:.doubao,enabled:true)==WordBook.pack,"preset fits all four model budgets")
check(tech.apply("让claude code和ClaudeCode调fast api、git hub、pytorch、codex")=="让Claude Code和Claude Code调FastAPI、GitHub、PyTorch、Codex","case and spacing")
check(tech.apply("mycodex codex_v2 /codex codex.md x.codex https://github.com cloud code scale codex-cli")=="mycodex codex_v2 /codex codex.md x.codex https://github.com cloud code scale codex-cli","protect identifiers, domains and unrelated words")
check(tech.apply("hermes agent 和 agent")=="Hermes Agent 和 Agent","prefer multiword names")
check(Vocabulary("Claude Code\nCloud Code => Claude Code").apply("Cloud Code 和 Cloud Storage")=="Claude Code 和 Cloud Storage","local explicit phrases")
check(Vocabulary("Foo\nFOO").apply("foo")=="foo","skip ambiguous case")
let withPack=try WordBook("Test\n扣得克斯 => Codex\nGitHub").addingPack()
check(Vocabulary(withPack).hints(for:.doubao,enabled:true)==WordBook.pack && Vocabulary(withPack).apply("扣得克斯")=="Codex" && Vocabulary(withPack).words.last=="Test","promote pack within budget, preserve aliases and other entries")
let repeatedPack=try WordBook(withPack).addingPack()
check(repeatedPack==withPack,"idempotent pack")
var capture=KeyCapture()
check(capture.handle(keyEvent(.keyDown,0,0)) == .invalid && capture.candidate==nil,"reject printable key")
check(capture.handle(keyEvent(.flagsChanged,62,rightCtrl)) == .waiting &&
    capture.handle(keyEvent(.keyDown,0,rightCtrl)) == .invalid &&
    capture.handle(keyEvent(.flagsChanged,62,0)) == .waiting,"reject modifier plus letter")
check(capture.handle(keyEvent(.flagsChanged,62,rightCtrl)) == .waiting &&
    capture.handle(keyEvent(.flagsChanged,56,rightCtrl|2)) == .invalid &&
    capture.handle(keyEvent(.flagsChanged,56,rightCtrl)) == .waiting &&
    capture.handle(keyEvent(.flagsChanged,62,0)) == .waiting,"reject multiple modifiers")
check(capture.handle(keyEvent(.keyDown,53,0)) == .cancelled,"cancel recording")
check(Shortcut.keys.prefix(4).map{$0.1}==[62,61,59,58],"preserve old key index")
check(Dictation.timing(total:713,polish:473)=="总耗时 713 ms · 其中 AI 润色 473 ms","polish time is part of total")
check(Dictation.timing(total:240)=="总耗时 240 ms","quick draft has no polish time")
check(Dictation.timing(total:1,polish:0).contains("其中 AI 润色 0 ms"),"zero is a measured duration")
var logbook=RecentDictations()
for i in 0...59 {
    let origin=DictationSource(date:Date(timeIntervalSince1970:Double(i)),name:"Editor \(i)")
    logbook.insert(Dictation(source:origin,text:"测试 Codex \(i)",report:"ok",engine:.streaming))
}
check(logbook.items.count==50 && logbook.items.first?.text=="测试 Codex 59" && logbook.items.last?.text=="测试 Codex 10","keep newest 50 records")
check(logbook.items.first?.source.date==Date(timeIntervalSince1970:59) && logbook.items.first?.source.name=="Editor 59","preserve start metadata")
check(logbook.items.filter{$0.matches("editor 59")}.count==1 && logbook.items.filter{$0.matches(" codex ")}.count==50,"search by source or text")
check(DictationSource(name:nil).name=="未知应用","unknown source fallback")
logbook.clear()
check(logbook.items.isEmpty,"clear history")

var recovery=ShortcutRecovery()
func recover(_ now:Double,_ trusted:Bool=true,changed:Bool=false,live:Bool=false,occupied:Bool=false,force:Bool=false)->Bool {
    recovery.needsInstall(trusted:trusted,changed:changed,live:live,occupied:occupied,force:force,now:now)
}
check(!recover(0,false) && !recover(1,false,force:true),"no re-prompt while permission missing")
check(recover(2,changed:true),"bind on grant")
check(!recover(2.5),"no tight retry")
check(recover(3) && !recover(4) && recover(6),"backoff for event tap failure")
check(!recover(100),"stop after three registration attempts")
check(recover(101,force:true),"explicit retry")
check(!recover(102,live:true),"healthy listener untouched")
check(!recover(103,occupied:true,force:true),"no listener reset during capture")
check(recover(104,false,changed:true,occupied:true),"revocation detaches even when busy")
check(!recover(105,false),"remain detached on revocation")
check(!recover(106,changed:true,occupied:true) && recover(107),"delayed install after capture")
check(!recover(109,live:true) && recover(110),"restore after later listener loss")

func checkCommandRouting(){
    let s=Shortcut()
    var fired=0
    s.editingInApp={true};s.toggleMode={true}
    s.pressed={fired+=1}
    for i in [6,7] {
        s.index=i
        let key=Shortcut.keys[i]
        let flags=NSEvent.ModifierFlags.command.rawValue | key.2
        let before=fired
        s.event(keyEvent(.flagsChanged,key.1,flags))
        s.event(keyEvent(.keyDown,9,flags))
        s.event(keyEvent(.flagsChanged,key.1,0))
        check(fired == before && !s.down,"Command-V does not toggle dictation "+key.0)
        s.event(keyEvent(.flagsChanged,key.1,flags))
        s.event(keyEvent(.flagsChanged,key.1,0))
        check(fired==before+1,"single tap toggles once "+key.0)
        s.toggleMode={false}
        s.event(keyEvent(.flagsChanged,key.1,flags))
        RunLoop.main.run(until:Date().addingTimeInterval(0.22))
        check(fired==before+2,"Command hold starts once "+key.0)
        s.event(keyEvent(.flagsChanged,key.1,0))
        s.toggleMode={true}
        s.editingInApp={false}
        s.event(keyEvent(.flagsChanged,key.1,flags))
        check(fired==before+3,"external Command starts without delay "+key.0)
        s.event(keyEvent(.flagsChanged,key.1,0))
        s.editingInApp={true}
    }
}
checkCommandRouting()

// Only synthetic vocabulary goes into the backup fixture.
do {
    let source=WordBook("扣得 => Codex\n扣带 => Codex\nSwiftUI\n语音工具 => WingType")
    let payload=try WordBackup(source).data()
    let object=try JSONSerialization.jsonObject(with:payload) as! [String:Any]
    let rows=object["entries"] as! [[String:Any]]
    check(Set(object.keys)==["version","entries"] && rows.allSatisfy{Set($0.keys)==["term","aliases"]},"vocabulary-only export schema")
    let backup=try WordBackup(data:payload)
    check(backup.book.entries==source.entries && backup.book.raw==source.raw,"ordered backup round trip with multiple aliases")
    check(Vocabulary(backup.book.raw).apply("扣得和扣带，swift ui 语音工具")=="Codex和Codex，SwiftUI WingType","restored corrections")
    let merged=try backup.merging(into:WordBook("Gemini\n可得 => CodeX\n扣得 => CodeX"))
    check(merged.entries.map(\.term)==["Gemini","CodeX","SwiftUI","WingType"] && merged.entries[1].aliases==["可得","扣得","扣带"],"preserve local spelling, aliases and hotword order")
    let repeated=try backup.merging(into:merged)
    check(repeated.raw==merged.raw,"duplicate import is a no-op")
    for conflict in ["扣得 => Other","扣带","SwiftUI => Other","a => b => c",(0..<150).map(String.init).joined(separator:"\n")] {
        let local=WordBook(conflict)
        let before=local.entries
        check((try? backup.merging(into:local))==nil && local.entries==before,"merge conflict or capacity failure leaves local data intact")
    }
    for bad in ["", "{}", #"{"version":2,"entries":[{"term":"Codex","aliases":[]}]}"#,
        #"{"version":1,"entries":[]}"#,
        #"{"version":1,"entries":[{"term":"A\nB","aliases":[]}]}"#,
        #"{"version":1,"entries":[{"term":"GitHub","aliases":["abc => 123"]}]}"#,
        #"{"version":1,"entries":[{"term":"One","aliases":["alias"]},{"term":"Two","aliases":["alias"]}]}"#,
        #"{"version":1,"entries":[{"term":"secret","aliases":["sk-mock"]}]}"#,
        String(repeating:"x",count:524289)] {
        check((try? WordBackup(data:Data(bad.utf8)))==nil,"reject invalid or unsafe vocabulary backup")
    }
    check((try? WordBackup(WordBook("sk-example")))==nil,"no key-like vocabulary in backup")
    let privateTerms=Vocabulary("GitHub\ngithub\nSK-example\nBearer abc\nname@example.org\nhttps://example.org\nexample.net\n/Users/Fake")
    check(privateTerms.hints(for:.streaming,enabled:true)==["GitHub"],"filter likely credentials, addresses and duplicate hotwords")
}

let standardEditor=EditorPolicy("org.example.editor")
for key in [kAXSubroleAttribute,"AXProtectedContent",kAXRoleAttribute] {
    let attrs:[String:Any]=[key:key=="AXProtectedContent" ? true as Any:"AXSecureTextField"]
    check(Target.secureAttributes{attrs[$0]},"single attribute protection "+key)
}
check(!Target.secureAttributes{ $0==kAXRoleAttribute ? "AXTextField":nil },"ordinary field still available")
check(standardEditor.sensitive(role:"AXSecureTextField") && standardEditor.sensitive(subrole:"AXSecureTextField"),"block password roles before microphone start")
check(standardEditor.sensitive(protected:true) && EditorPolicy("com.apple.Passwords").sensitive(),"block explicitly protected fields and Passwords")
check(!standardEditor.sensitive(role:"AXTextArea") && !EditorPolicy("com.apple.Terminal").sensitive(),"ordinary dictation remains independent of insertion policy")
