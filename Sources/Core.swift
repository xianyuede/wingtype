import Foundation

enum Format {
    static func sentence(_ raw:String, appendPeriod:Bool=true) -> String {
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard appendPeriod,let last=text.last,!last.isPunctuation else{return text}
        return text+"。"
    }
    static func repetitive(_ text: String) -> Bool {
        let normalized = text.filter { $0.isLetter || $0.isNumber }
        return normalized.range(of: #"(.{10,90}?)\1{2,}"#, options: .regularExpression) != nil
    }
    static func paragraph(_ text: String) -> String {
        let lines = text.split(whereSeparator: { $0.isNewline })
        var output = ""
        for l in lines {
            let s = l.trimmingCharacters(in: .whitespaces)
            if s.isEmpty { continue }
            if let left = output.last, let right = s.first, left.isASCII, right.isASCII,
               (left.isLetter || left.isNumber || ",.!?:;".contains(left)),
               (right.isLetter || right.isNumber) { output.append(" ") }
            output += s
        }
        // Never rewrite punctuation inside a filename, URL or number.
        return output.replacingOccurrences(of: "(?<=[一-鿿]),(?=[一-鿿])", with:"，", options:.regularExpression)
            .replacingOccurrences(of:"[\\t ]+",with:" ", options:.regularExpression)
    }
}

enum Phase { case idle, capturing, finishing }
struct Session {
    private(set) var phase: Phase = .idle
    private(set) var id = 0
    mutating func begin() -> Int? {
        guard phase == .idle else { return nil }
        id += 1
        phase = .capturing
        return id
    }
    mutating func release() -> Bool {
        guard phase == .capturing else { return false }
        phase = .finishing
        return true
    }
    func valid(_ token:Int) -> Bool { phase != .idle && token == id }
    mutating func stop() { phase = .idle }
}

struct WordEntry:Identifiable,Equatable,Codable {
    var term:String
    var aliases:[String]=[]
    var id:String {term}
    var lines:[String] {aliases.isEmpty ? [term] : aliases.map{$0+" => "+term}}
    static func cleaned(_ value:String)->String {value.trimmingCharacters(in:.whitespacesAndNewlines)}
    static func valid(_ s:String)->Bool {
        !s.isEmpty && s.count<=60 && !s.contains("=>") && !s.contains(where:{$0.isNewline})
    }
    func matches(_ query:String)->Bool {
        query.isEmpty || ([term]+aliases).contains{$0.localizedCaseInsensitiveContains(query)}
    }
}

struct WordBook {
    static let pack=["Claude Code","Agent","Harness","Codex","Hermes Agent","MCP","SwiftUI","FastAPI","LangChain","NumPy","GitHub","PyTorch"]
    var entries=[WordEntry]()
    var issues=[String]()
    private(set) var literal=[String:String]()
    var raw:String {entries.flatMap(\.lines).joined(separator:"\n")}
    init(_ raw:String) {
        let lines=raw.split(whereSeparator:{$0.isNewline})
        if lines.count>150 {issues.append(tr("超过 150 行，请先精简词库","Limit vocabulary to 150 lines."))}
        for (i,line) in lines.prefix(150).enumerated() {
            let parts=line.components(separatedBy:"=>").map(WordEntry.cleaned)
            if parts==[""] {continue}
            guard parts.count<=2,parts.allSatisfy(WordEntry.valid),let term=parts.last else {
                issues.append(tr("第 \(i+1) 行格式有误，每项限 60 字","Check line \(i+1). Each entry must be at most 60 characters."));continue
            }
            if !entries.contains(where:{$0.term==term}) {entries.append(WordEntry(term:term))}
            if parts.count==2,let j=entries.firstIndex(where:{$0.term==term}) {
                let key=parts[0]
                if let other=literal[key],other != term {issues.append(tr("「\(key)」对应多个词，请先修改","“\(key)” maps to multiple terms."))}
                literal[key]=term
                if !entries[j].aliases.contains(key) {entries[j].aliases.append(key)}
            }
        }
    }
    func duplicate(_ term:String,except old:String?=nil)->WordEntry? {
        entries.first{$0.term != old && $0.term.lowercased()==WordEntry.cleaned(term).lowercased()}
    }
    func updating(_ proposal:WordEntry,old:String?=nil,first:Bool=false)throws->String {
        if let issue=issues.first {throw Problem(issue)}
        let name=WordEntry.cleaned(proposal.term)
        guard WordEntry.valid(name) else{throw Problem(tr("请填写正确拼写，限 60 字，不能包含换行或 =>","Use up to 60 characters without line breaks or =>."))}
        let existing=duplicate(name,except:old)
        let target=existing?.term ?? name
        let before=entries.firstIndex{$0.term==(existing?.term ?? old)} ?? 0
        var others=entries.filter{$0.term != old && $0.term != existing?.term}
        var value=existing ?? WordEntry(term:target)
        for word in proposal.aliases.map(WordEntry.cleaned) where !word.isEmpty {
            guard WordEntry.valid(word) else{throw Problem(tr("误写限 60 字，不能包含换行或 =>","Use up to 60 characters without line breaks or =>."))}
            guard word != target,!value.aliases.contains(word) else{continue}
            if let owner=others.first(where:{$0.aliases.contains(word) || $0.term==word}) {
                throw Problem(tr("「\(word)」已用于「\(owner.term)」","“\(word)” already belongs to “\(owner.term)”."))
            }
            value.aliases.append(word)
        }
        if let owner=others.first(where:{$0.aliases.contains(target)}) {throw Problem(tr("该拼写已是「\(owner.term)」的误写","Already an error for “\(owner.term)”."))}
        others.insert(value,at:first ? 0:min(before,others.count))
        let lines=others.flatMap(\.lines)
        guard lines.count<=150 else{throw Problem(tr("词库最多 150 行，请先精简词条或误写","Limit vocabulary to 150 lines."))}
        return lines.joined(separator:"\n")
    }
    func addingPack()throws->String {
        var book=self
        for term in Self.pack.reversed() {
            let word=book.duplicate(term) ?? WordEntry(term:term)
            book=WordBook(try book.updating(word,first:true))
        }
        return book.raw
    }
}

struct Vocabulary {
    static let initial = "WingType\nCodex\nGitHub\nGlaido\nHermes Agent"
    let words:[String]
    private let regex:NSRegularExpression?
    private let literal:[String:String]
    private let standard:[String:String]
    private static func folded(_ s:String)->String {s.lowercased().replacingOccurrences(of:" ",with:"")}
    init(_ raw:String) {
        let book=WordBook(raw)
        words=book.entries.map(\.term)
        literal=book.literal
        var rules=[(Int,String)](), forms=[String:String]()
        let boundary="[a-zA-Z0-9_]"
        for key in book.literal.keys.sorted() {
            let e=NSRegularExpression.escapedPattern(for:key)
            let simple=key.allSatisfy{$0.isASCII && ($0.isLetter || $0.isNumber || $0=="_")}
            rules.append((key.count,simple ? "(?<!"+boundary+")"+e+"(?!"+boundary+")":e))
        }
        // Infer only case and spacing at existing word or camel-case boundaries.
        // Never guess homophones, normalize short words, or edit path components.
        let candidates=words.filter{$0.count>=3 && $0.range(of:"^[A-Za-z][a-zA-Z0-9 ]*$",options:.regularExpression) != nil}
        let counts=Dictionary(grouping:candidates,by:Self.folded)
        for word in candidates {
            let folded=Self.folded(word)
            guard counts[folded]?.count==1 else{continue}
            forms[folded]=word
            let parts=word.replacingOccurrences(of:"([a-z])([A-Z])",with:"$1 $2",options:.regularExpression)
                .split(separator:" ").map(String.init)
            let body=parts.joined(separator:" ?")
            let edge="[a-zA-Z0-9_/@#=+%$-]"
            rules.append((word.count,"(?<!"+edge+")(?<![a-zA-Z0-9_]\\.)(?i:"+body+")(?!"+edge+"|\\.[a-zA-Z0-9_])"))
        }
        standard=forms
        let pattern=rules.sorted{$0.0>$1.0}.map{$0.1}.joined(separator:"|")
        regex=pattern.isEmpty ? nil:try? NSRegularExpression(pattern:pattern)
    }
    func apply(_ text:String)->String {
        guard let regex else{return text}
        let out=NSMutableString(string:text)
        for match in regex.matches(in:text,range:NSRange(location:0,length:out.length)).reversed() {
            let hit=out.substring(with:match.range)
            if let replacement=literal[hit] ?? standard[Self.folded(hit)] {out.replaceCharacters(in:match.range,with:replacement)}
        }
        return out as String
    }
}

enum Provider:String, CaseIterable, Identifiable {
    case aliyun, deepseek, volcano
    var id:String { rawValue }
    var title:String { self == .deepseek ? "DeepSeek" : self == .aliyun ? tr("阿里云百炼","Alibaba Cloud") : tr("火山引擎","Volcengine") }
    var models:[Engine] { Engine.allCases.filter { $0.provider == self } }
    var guide:String {
        self == .deepseek ? "https://api-docs.deepseek.com/zh-cn/" : self == .aliyun ? "https://bailian.console.aliyun.com/" :
            "https://docs.volcengine.com/docs/doubao-voice/bidirectional-streaming-automatic-speech-recognition-websocket?lang=zh"
    }
}
enum Engine:String, CaseIterable, Identifiable {
    case system, streaming="qwen-audio-3.1-asr-flash-streaming"
    case message="qwen-audio-3.1-asr-flash-message", aliyun="fun-asr-realtime"
    case doubao="volc.seedasr.sauc.duration"
    var id:String { rawValue }
    var provider:Provider? {
        switch self {
        case .system: return nil
        case .doubao: return .volcano
        default: return .aliyun
        }
    }
    var cloud:Bool { provider != nil }
    var title:String {
        switch self {
        case .system:return tr("系统中文听写","Apple Speech (Chinese)")
        case .aliyun:return "Fun-ASR Realtime"
        case .message:return tr("千问 3.1 · Message","Qwen 3.1 · Message")
        case .streaming:return tr("千问 3.1 · Streaming","Qwen 3.1 · Streaming")
        case .doubao:return tr("豆包流式识别 2.0","Doubao Streaming 2.0")
        }
    }
    var note:String {
        switch self {
        case .system:return tr("系统内置 · 55 秒","On device · 55 s")
        case .aliyun:return tr("实时听写 · 词汇上下文","Live · Context")
        case .message:return tr("语音输入 · 即时热词","Voice input · Hotwords")
        case .streaming:return tr("持续转写 · 即时热词","Streaming · Hotwords")
        case .doubao:return tr("双向流式 · 小时版","Duplex · Hourly")
        }
    }
    static func restored(_ prefs:UserDefaults)->Engine {
        guard let saved=prefs.string(forKey:"engine") else{return .system}
        // Only rewrite the retired option. Preserve unknown IDs for later versions.
        if saved=="mlx" {prefs.set(Engine.system.rawValue,forKey:"engine")}
        return Engine(rawValue:saved) ?? .system
    }
}

extension Vocabulary {
    // Only canonical spellings may leave the device, never the replacement pairs.
    func hints(for model:Engine, enabled:Bool)->[String] {
        guard enabled, model.cloud else{return []}
        var terms=[String](), budget=model == .doubao ? 96 : 380
        var seen=Set<String>()
        for word in words {
            let ascii=word.utf8.allSatisfy { $0<128 }
            guard word.count <= (ascii ? 30 : 15), word.rangeOfCharacter(from:.letters) != nil,
                  !word.contains("/"),!word.contains("\\"),!word.contains("@"),
                  word.range(of:#"(?i)(sk-|bearer\s+|api[_ -]?key|token\s*[:=]|\bwww\.|(?:[a-z0-9-]+\.)+[a-z]{2,}(?:[:?#]|$))"#,options:.regularExpression)==nil,
                  seen.insert(word.lowercased()).inserted else {continue}
            if model == .aliyun || model == .doubao {
                let cost=(model == .doubao ? word.utf8.count : word.count)+1
                guard cost<=budget else { continue }
                budget-=cost
            }
            terms.append(word)
        }
        return terms
    }
}

struct DictationSource {
    let date:Date
    let name:String
    let bundleID:String?
    init(date:Date=Date(),name:String?,bundleID:String?=nil) {
        self.date=date
        self.name=name.flatMap{$0.isEmpty ? nil:$0} ?? tr("未知应用","Unknown app")
        self.bundleID=bundleID
    }
}

enum EditOutcome {
    case quick, polished, unchanged, rejected, failed, timedOut
    var label:String {
        switch self {
        case .quick:return tr("快速","Quick")
        case .polished:return tr("AI 已润色","AI polished")
        case .unchanged:return tr("AI 未改动","AI unchanged")
        case .timedOut:return tr("润色超时 · 使用原稿","Polish timed out · Draft used")
        case .rejected:return tr("AI 改动未采用 · 保留原稿","AI edit rejected · Draft kept")
        case .failed:return tr("润色失败 · 保留原稿","Polish failed · Draft kept")
        }
    }
}

struct Dictation:Identifiable {
    static func timing(total:Int,polish:Int?=nil)->String {
        let label=tr("总耗时 \(total) ms","Total \(total) ms")
        guard let polish else{return label}
        return label+tr(" · 其中 AI 润色 \(polish) ms"," · including \(polish) ms for AI polish")
    }

    let id=UUID()
    let source:DictationSource
    let text:String
    let report:String
    let engine:Engine
    var quickDraft:String?=nil
    var original:String?=nil
    var edit:EditOutcome = .quick
    var rejected:String?=nil
    var delivery:String?=nil
    var needsReview:Bool {report.contains("未完成") || report.contains("疑似重复") || report.contains("Incomplete · Review") || report.contains("Possible repeat · Review")}
    func matches(_ query:String)->Bool {
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return q.isEmpty || text.localizedCaseInsensitiveContains(q) || source.name.localizedCaseInsensitiveContains(q)
    }
}

struct RecentDictations {
    static let limit=50
    private(set) var items=[Dictation]()
    mutating func insert(_ item:Dictation) {
        items.insert(item,at:0)
        if items.count>Self.limit {items.removeLast()}
    }
    mutating func clear(){items.removeAll()}
}

enum AppLanguage:String,CaseIterable {
    case chinese="zh-Hans", english="en"
    var title:String { self == .english ? "English":"简体中文" }
    #if FIXTURE
    static let fixtureDomain="studio.xianyue.wingtype.fixture.settings"+(ProcessInfo.processInfo.environment["QV_OFFLINE_RUN"].map{"."+$0} ?? "")
    static let defaults=UserDefaults(suiteName:fixtureDomain)!
    #else
    static let defaults=UserDefaults.standard
    #endif
    static var current:Self {
        get { Self(rawValue:defaults.string(forKey:"uiLanguage") ?? "") ?? .chinese }
        set { defaults.set(newValue.rawValue,forKey:"uiLanguage") }
    }
}
func tr(_ chinese:String,_ english:String)->String {
    AppLanguage.current == .english ? english:chinese
}
