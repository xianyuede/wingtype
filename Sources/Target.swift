import AppKit
import ApplicationServices

private func value(_ node:AXUIElement,_ attribute:String)->CFTypeRef? {
    var result:CFTypeRef?
    guard AXUIElementCopyAttributeValue(node,attribute as CFString,&result) == .success else {return nil}
    return result
}
private func child(_ node:AXUIElement,_ attribute:String)->AXUIElement? {
    guard let v=value(node,attribute),CFGetTypeID(v)==AXUIElementGetTypeID() else {return nil}
    return (v as! AXUIElement)
}
// Bundle identifiers are used only for safety exclusions, never to grant input.
struct EditorPolicy {
    enum Mode { case paste, container, reject }
    let bundle:String
    init(_ name:String){bundle=name.lowercased()}
    // Recording is restricted to clearly identified sensitive contexts.
    // The separate insertion policy also excludes terminals and unknown controls.
    func sensitive(role:String="",subrole:String="",protected:Bool=false)->Bool {
        protected || role=="AXSecureTextField" || subrole=="AXSecureTextField" ||
        ["com.apple.loginwindow","com.apple.passwords","com.apple.keychainaccess"].contains(bundle)
    }
    var blocked:Bool {
        ["terminal","iterm","wezterm","alacritty","ghostty","kitty","1password","keychain",
         "passwords","bitwarden","warp","tabby","keepass","lastpass"].contains(where:bundle.contains)
    }
    func classify(role:String,editable:Bool,protected:Bool,enabled:Bool,
                  hasEditorSurface:Bool=false)->Mode {
        guard !blocked,!protected,enabled else{return .reject}
        let controls=["AXButton","AXRadioButton","AXCheckBox","AXMenu","AXMenuItem","AXMenuBar",
                      "AXPopUpButton","AXToolbar","AXSlider","AXLink","AXTabGroup","AXSecureTextField"]
        if controls.contains(role) {return .reject}
        if editable || ["AXTextArea","AXTextField","AXComboBox","AXSearchField"].contains(role) {return .paste}
        // Never treat file views, launchers or system UI as opaque text editors.
        guard !["com.apple.finder","com.apple.dock","com.apple.systemuiserver","com.apple.loginwindow"].contains(bundle) else{return .reject}
        if ["AXWebArea","AXGroup","AXScrollArea","AXLayoutArea","AXGenericElement","AXPane","AXSplitGroup"].contains(role) {
            return .container
        }
        if hasEditorSurface && ["","AXUnknown","AXApplication","AXWindow","AXStaticText","AXList","AXOutline","AXTable","AXCell"].contains(role) {return .container}
        return .reject
    }
}

private func settable(_ element:AXUIElement,_ attribute:String)->Bool {
    var writable:DarwinBoolean=false
    return AXUIElementIsAttributeSettable(element,attribute as CFString,&writable) == .success && writable.boolValue
}
// A dispatched paste has no acknowledgement from the destination. Do not
// infer failure from its contents or send it twice.
enum InsertionResult:Equatable {
    case sent(String), withheld(String)
    var message:String {
        switch self {case .sent(let s),.withheld(let s):return s}
    }
}

struct Target {
    let pid:pid_t
    let window:AXUIElement
    let field:AXUIElement?
    let name:String
    let mode:EditorPolicy.Mode
    let role:String
    let editorSurface:Bool
    var selection:NSRange?=nil

    // A browser can omit app-level focus while macOS still has a focused
    // element. Never accept another process or a different window as a fallback.
    static func verifiedFocus(_ candidate:AXUIElement?,pid:pid_t,window:AXUIElement,
                              owner:(AXUIElement)->pid_t?,parentWindow:(AXUIElement)->AXUIElement?)->AXUIElement? {
        guard let candidate,owner(candidate)==pid,let actual=parentWindow(candidate),
              CFEqual(window,actual) else{return nil}
        return candidate
    }
    private static func systemFocus()->AXUIElement? {
        let system=AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system,0.04)
        guard let field=child(system,kAXFocusedUIElementAttribute) else{return nil}
        AXUIElementSetMessagingTimeout(field,0.04)
        return field
    }
    private static func owner(_ node:AXUIElement)->pid_t? {
        var pid:pid_t=0
        return AXUIElementGetPid(node,&pid) == .success ? pid:nil
    }

    // Reading the application role lets Chromium start exposing web controls.
    // No permission prompts, field contents or screen reader flags.
    static func sensitiveFocus(_ front:NSRunningApplication)->Bool {
        let policy=EditorPolicy(front.bundleIdentifier ?? "")
        if policy.sensitive() {return true}
        if front.processIdentifier==getpid(),let editor=NSApp.keyWindow?.firstResponder as? NSTextView,
           editor.delegate is NSSecureTextField {return true}
        guard AXIsProcessTrusted() else{return false}
        let app=AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app,0.04)
        var focus=child(app,kAXFocusedUIElementAttribute)
        if focus==nil {
            _=value(app,kAXRoleAttribute)
            if let candidate=systemFocus(),owner(candidate)==front.processIdentifier {focus=candidate}
        }
        guard let field=focus else{return false}
        AXUIElementSetMessagingTimeout(field,0.04)
        var result:CFArray?
        let keys=[kAXRoleAttribute,kAXSubroleAttribute,"AXProtectedContent"]
        let status=AXUIElementCopyMultipleAttributeValues(field,keys as CFArray,[],&result)
        guard status == .success,let attrs=result as? [Any],attrs.count==keys.count else {
            // Some controls expose individual attributes only. Do not retry timeouts.
            guard status == .notImplemented || status == .attributeUnsupported || status == .success else{return false}
            return secureAttributes {value(field,$0)}
        }
        return policy.sensitive(role:attrs[0] as? String ?? "",subrole:attrs[1] as? String ?? "",
                                protected:attrs[2] as? Bool == true)
    }

    static func secureAttributes(_ read:(String)->Any?)->Bool {
        (read(kAXSubroleAttribute) as? String) == "AXSecureTextField" ||
        (read("AXProtectedContent") as? Bool) == true ||
        (read(kAXRoleAttribute) as? String) == "AXSecureTextField"
    }

    // Compare positions only. Never read field contents or selected text.
    private static func selectionRange(_ field:AXUIElement)->NSRange? {
        guard let raw=value(field,kAXSelectedTextRangeAttribute),CFGetTypeID(raw)==AXValueGetTypeID() else{return nil}
        var range=CFRange()
        guard AXValueGetValue(raw as! AXValue,.cfRange,&range),range.location>=0,range.length>=0 else{return nil}
        return NSRange(location:range.location,length:range.length)
    }
    static var failure=tr("未找到输入框","No text field")

    // No field values, labels, window titles or selected text are read.
    private static func restricted(_ field:AXUIElement)->Bool {
        var node:AXUIElement?=field
        for _ in 0..<8 {
            guard let current=node else {break}
            var result:CFArray?
            let attributes=[kAXRoleAttribute,kAXSubroleAttribute,"AXProtectedContent","AXDOMClassList","AXDOMIdentifier"]
            guard AXUIElementCopyMultipleAttributeValues(current,attributes as CFArray,[],&result) == .success,
                  let attrs=result as? [Any],attrs.count==attributes.count else {
                if CFEqual(current,field) {
                    return secureAttributes {value(field,$0)}
                }
                break
            }
            if (attrs[0] as? String) == "AXSecureTextField" || (attrs[1] as? String) == "AXSecureTextField" ||
               (attrs[2] as? Bool) == true {return true}
            let tags=(attrs[3] as? [String] ?? [])+[attrs[4] as? String ?? ""]
            if tags.contains(where:{$0.lowercased().contains("xterm") || $0.lowercased().contains("terminal-wrapper")}) {return true}
            if (attrs[0] as? String) == "AXWindow" {break}
            node=child(current,kAXParentAttribute)
        }
        return false
    }
    // Only inspect keyboard equivalents on ambiguous controls. Never read menu titles.
    private static func canPaste(_ app:AXUIElement)->Bool {
        guard let bar=child(app,kAXMenuBarAttribute),
              let entries=value(bar,kAXChildrenAttribute) as? [AXUIElement] else{return false}
        let limit=ProcessInfo.processInfo.systemUptime+0.065
        for entry in entries.prefix(12) {
            guard ProcessInfo.processInfo.systemUptime<limit else{return false}
            guard let menu=(value(entry,kAXChildrenAttribute) as? [AXUIElement])?.first,
                  let commands=value(menu,kAXChildrenAttribute) as? [AXUIElement] else{continue}
            for item in commands.prefix(40) {
                guard ProcessInfo.processInfo.systemUptime<limit else{return false}
                if (value(item,kAXMenuItemCmdCharAttribute) as? String)?.lowercased()=="v",
                   (value(item,kAXMenuItemCmdModifiersAttribute) as? Int)==0,
                   (value(item,kAXEnabledAttribute) as? Bool)==true {return true}
            }
        }
        return false
    }
    static func snapshot(prepare:Bool=false,surfaceHint:Bool?=nil)->Target? {
        failure=tr("请授权辅助功能","Allow Accessibility")
        guard AXIsProcessTrusted(),let front=NSWorkspace.shared.frontmostApplication else {return nil}
        let policy=EditorPolicy(front.bundleIdentifier ?? "")
        failure=tr("请先点入普通输入框","Click a text field first")
        guard front.processIdentifier != getpid(), !policy.blocked else {return nil}
        let app=AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app,0.12)
        // Chromium can initially report just its window. Request the AX tree once
        // per gesture, using the framework or supported attribute, not the app name.
        var web=surfaceHint ?? (front.bundleURL.map{
            FileManager.default.fileExists(atPath:$0.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
        } == true || settable(app,"AXManualAccessibility"))
        if prepare {
            if (value(app,"AXManualAccessibility") as? Bool) == true {
                web=true
            } else if web || child(app,kAXFocusedUIElementAttribute)==nil {
                if AXUIElementSetAttributeValue(app,"AXManualAccessibility" as CFString,kCFBooleanTrue) == .success {web=true}
            }
        }
        failure=tr("无法确认原窗口","Window unavailable")
        var field=child(app,kAXFocusedUIElementAttribute)
        let missing=field==nil
        guard let win=child(app,kAXFocusedWindowAttribute) ?? field.flatMap({child($0,kAXWindowAttribute)}) ?? child(app,kAXMainWindowAttribute) else{return nil}
        if field==nil,let candidate=systemFocus() {
            field=verifiedFocus(candidate,pid:front.processIdentifier,window:win,owner:owner,
                                parentWindow:{child($0,kAXWindowAttribute)})
            guard field != nil else{return nil}
        }
        let role=field.flatMap {value($0,kAXRoleAttribute) as? String} ?? ""
        let protected=field.map{restricted($0)} ?? false
        let enabled=field.flatMap {value($0,kAXEnabledAttribute) as? Bool} != false
        let editor=field.map{ (value($0,"AXEditable") as? Bool) == true || settable($0,kAXSelectedTextAttribute) } ?? false
        if prepare && !protected && enabled && !editor && !web &&
            ["","AXUnknown","AXApplication","AXWindow","AXStaticText","AXList","AXOutline","AXTable","AXCell"].contains(role) {
            web=canPaste(app)
        }
        let mode=policy.classify(role:role,editable:editor,protected:protected,enabled:enabled,hasEditorSurface:web)
        failure=protected ? tr("受保护的输入区域","Protected field"):tr("不支持输入 · ","Unsupported input · ")+(role.isEmpty ? tr("无焦点","No focus"):String(role.prefix(18)))
        guard mode != .reject else{return nil}
        // Never promote an opaque system-wide container to an editor.
        // Keep only its window as an anchor for the early focus probes.
        if missing,field != nil,mode == .container {field=nil}
        return Target(pid:front.processIdentifier,window:win,field:field,
                      name:String((front.localizedName ?? tr("原窗口","Original window")).prefix(14)),mode:mode,role:role,editorSurface:web,selection:field.flatMap(selectionRange))
    }
    func sameWindow(_ other:Target)->Bool {
        pid==other.pid && CFEqual(window,other.window)
    }
    func sameInput(_ other:Target)->Bool {
        guard sameWindow(other),
              role==other.role,mode==other.mode,selection==other.selection else {return false}
        guard let f=field,let g=other.field else{return false}
        return CFEqual(f,g)
    }
    func matches()->Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier==pid,
              let other=Target.snapshot(surfaceHint:editorSurface) else{return false}
        return sameInput(other)
    }
    func paste(_ text:String)->InsertionResult {
        guard !text.isEmpty else {return .withheld(tr("没有识别到文字","No speech detected"))}
        guard field != nil else{return .withheld(tr("无法确认输入框 · 已保留","Field unavailable · Saved"))}
        let outcome=Clipboard.send(text,to:self)
        // Only fall back before a paste was sent. Never retry an unconfirmed write.
        if outcome == .withheld(Clipboard.unavailable),mode == .paste,let f=field,
           settable(f,kAXSelectedTextAttribute),matches(),
           AXUIElementSetAttributeValue(f,kAXSelectedTextAttribute as CFString,text as CFString) == .success {
            return .sent(tr("已直接写入输入框","Text inserted"))
        }
        return outcome
    }
}


enum Clipboard {
    static var unavailable:String {tr("剪贴板受保护 · 已保留","Protected clipboard · Saved")}
    static var restore:(()->Void)?
    private static var generation=0
    static func send(_ text:String,to target:Target)->InsertionResult {
        guard let source=CGEventSource(stateID:.privateState),
              let down=CGEvent(keyboardEventSource:source,virtualKey:9,keyDown:true),
              let up=CGEvent(keyboardEventSource:source,virtualKey:9,keyDown:false),
              target.matches() else {return .withheld(tr("输入位置已变化 · 已保留","Focus changed · Saved"))}
        down.flags = .maskCommand;up.flags = .maskCommand
        let failure=transmit(text,board:.general,valid:target.matches) {
            down.postToPid(target.pid);up.postToPid(target.pid)
        }
        if let failure {return .withheld(failure)}
        return .sent(tr("已向","Paste sent to ")+target.name+tr("发出粘贴",""))
    }
    static func transmit(_ text:String,board pb:NSPasteboard,valid:()->Bool,send:()->Void)->String? {
        restore?();restore=nil
        generation+=1
        let batch=generation
        let count=pb.changeCount
        var saved=[NSPasteboardItem]()
        var total=0
        let original=pb.pasteboardItems ?? []
        if original.isEmpty && !(pb.types ?? []).isEmpty {return unavailable}
        // A later type or item can protect the whole board. Inspect metadata
        // before requesting any payload, including lazily provided data.
        let formats=original.map { $0.types }
        let protected=["concealed","transient","promised","password"]
        guard !formats.joined().contains(where:{ type in
            protected.contains(where:type.rawValue.lowercased().contains)
        }) else{return unavailable}
        guard pb.changeCount==count else{return tr("输入位置已变化 · 已保留","Focus changed · Saved")}
        for (item,types) in zip(original,formats) {
            let backup=NSPasteboardItem()
            for type in types {
                guard let data=item.data(forType:type),data.count<=32_000_000-total,
                      backup.setData(data,forType:type) else {return unavailable}
                total+=data.count
            }
            saved.append(backup)
        }
        guard valid(),pb.changeCount==count else{return tr("输入位置已变化 · 已保留","Focus changed · Saved")}
        pb.clearContents()
        let ok=pb.setString(text,forType:.string)
        let written=pb.changeCount
        let undo={
            if pb.changeCount==written {
                pb.clearContents()
                if !saved.isEmpty {_=pb.writeObjects(saved)}
            }
        }
        guard ok,valid(),pb.changeCount==written else {undo();return tr("粘贴已中止 · 已保留","Paste stopped · Saved")}
        restore=undo
        send()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {
            if batch==generation {restore?();restore=nil}
        }
        return nil
    }
}

final class Shortcut {
    // Existing indices 0...3 are persisted by earlier releases. Append only.
    static let keys:[(String,UInt16,UInt)] = {
        var list:[(String,UInt16,UInt)]=[
            ("右 Control",62,0x2000),("右 Option",61,0x40),("左 Control",59,1),("左 Option",58,0x20),
            ("右 Shift",60,4),("左 Shift",56,2),("右 Command",54,16),("左 Command",55,8),
            ("Fn / 🌐",63,NSEvent.ModifierFlags.function.rawValue)
        ]
        let codes:[UInt16]=[122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90]
        for (i,code) in codes.enumerated(){list.append(("F"+String(i+1),code,0))}
        return list
    }()
    static func displayName(_ index:Int)->String {
        let name=keys[index].0
        return AppLanguage.current == .english ? name.replacingOccurrences(of:"左 ",with:"Left ").replacingOccurrences(of:"右 ",with:"Right "):name
    }
    static func solo(index:Int,flags:UInt)->Bool {
        let key=keys[index]
        var other:NSEvent.ModifierFlags=[.control,.option,.shift,.command,.function]
        switch key.1 {
        case 59,62:other.remove(.control)
        case 58,61:other.remove(.option)
        case 56,60:other.remove(.shift)
        case 54,55:other.remove(.command)
        default:other.remove(.function)
        }
        let sides:UInt=0x207f
        let mask=key.2==0 ? sides:sides | NSEvent.ModifierFlags.function.rawValue
        return flags & mask == key.2 && flags & other.rawValue == 0
    }
    private var passiveGate=ModifierGate()
    private var tap:ModifierTap?
    var isolated:Bool {tap?.enabled == true}
    var index=0 {didSet {
        if oldValue != index {
            cancelPending();down=false;passiveGate=ModifierGate()
            if (Self.keys[index].2==0) != (Self.keys[oldValue].2==0),local != nil {install()}
            else {tap?.select(index)}
        }
    }}
    var down=false
    var pressed:()->Void={}
    var received:()->Void={}
    var released:()->Void={}
    var moved:()->Void={}
    var abort:()->Void={}
    var active:()->Bool={false}
    private var global:Any?
    private var local:Any?
    var isHeld:Bool {
        let key=Self.keys[index]
        return CGEventSource.keyState(.hidSystemState,key:key.1) ||
            CGEventSource.keyState(.combinedSessionState,key:key.1) ||
            CGEventSource.flagsState(.combinedSessionState).rawValue & UInt64(key.2) != 0
    }
    // Give an in-app Command chord a chance to reach the field editor before
    // starting the microphone. Global dictation keeps its original timing.
    var editingInApp:()->Bool={false}
    var toggleMode:()->Bool={false}
    private var pendingPress:DispatchWorkItem?
    private func cancelPending(){
        pendingPress?.cancel();pendingPress=nil
    }
    private func route(_ action:ModifierGate.Action){
        switch action {
        case .press:
            guard !down else{return}
            down=true
            received()
            let code=Self.keys[index].1
            guard (code==54 || code==55) && editingInApp() else{pressed();return}
            let task=DispatchWorkItem { [weak self] in
                guard let self,self.down,self.pendingPress != nil else{return}
                self.pendingPress=nil
                self.pressed()
            }
            pendingPress=task
            DispatchQueue.main.asyncAfter(deadline:.now()+0.16,execute:task)
        case .release:
            guard down else{return}
            down=false
            if pendingPress != nil {
                cancelPending()
                if toggleMode() {pressed();released()}
            } else {released()}
        case .cancel:
            cancelPending();down=false
            if active(){abort()}
        case .consume,.pass:break
        }
    }
    func shutdown(){
        cancelPending()
        tap?.stop();tap=nil
        down=false;passiveGate=ModifierGate()
        if let g=global {NSEvent.removeMonitor(g)}
        if let l=local {NSEvent.removeMonitor(l)}
        local=nil;global=nil
    }
    func install(){
        shutdown()
        var events:NSEvent.EventTypeMask=[.flagsChanged,.keyDown,.leftMouseDown,.rightMouseDown,.otherMouseDown]
        if Self.keys[index].2==0 {events.insert(.keyUp)}
        if AXIsProcessTrusted() {
            let candidate=ModifierTap(index){ [weak self] action in
                self?.route(action)
            }
            if candidate.start(){tap=candidate}
            global=NSEvent.addGlobalMonitorForEvents(matching:events){[weak self] e in self?.event(e)}
        } else {global=nil}
        local=NSEvent.addLocalMonitorForEvents(matching:events){[weak self] e in
            self?.event(e,inApp:true);return e
        }
    }
    func event(_ e:NSEvent,inApp:Bool=false){
        // A consumed global event never arrives locally. When the secure field
        // owns keyboard input, handle only events AppKit sends to our own window.
        let localEditor=inApp && e.window?.firstResponder is NSTextView
        let key=Self.keys[index]
        let result:ModifierGate.Action
        if e.type == .keyDown || e.type == .keyUp {
            if key.2==0 && e.keyCode==key.1 {
                guard !isolated || localEditor else{return}
                result=passiveGate.function(code:e.keyCode,pressed:e.type == .keyDown,
                    repeatKey:e.isARepeat,flags:e.modifierFlags.rawValue,index:index)
            } else {
                if e.type == .keyDown && pendingPress != nil {
                    cancelPending();down=false
                    return
                }
                if e.type == .keyDown && active() {
                    if e.keyCode==53 || down {abort()} else {moved()}
                }
                return
            }
        } else if e.type == .flagsChanged {
            guard !isolated || localEditor else{return}
            result=passiveGate.route(code:e.keyCode,flags:e.modifierFlags.rawValue,index:index)
        } else {if active(){moved()};return}
        route(result)
    }
}
