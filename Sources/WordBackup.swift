import Foundation

// The archive is deliberately independent of preferences, credentials and history.
struct WordBackup {
    private struct File:Codable {
        let version:Int
        let entries:[WordEntry]
    }
    private static let limit=512*1024
    private static var invalid:Problem {
        Problem(tr("无法读取词库，请选择 WingType 导出的 JSON 文件。","Choose a valid WingType vocabulary JSON file."))
    }
    let book:WordBook
    init(_ source:WordBook)throws {
        if let issue=source.issues.first {throw Problem(issue)}
        guard !source.entries.isEmpty else {throw Problem(tr("词库为空。","The vocabulary is empty."))}
        let terms=Set(source.entries.map(\.term))
        for entry in source.entries {
            for alias in entry.aliases where alias != entry.term && terms.contains(alias) {
                throw Problem(tr("「\(alias)」同时是标准词和其他词的误写，请先修改。","“\(alias)” is also a spelling for another term. Resolve the conflict first."))
            }
            for word in [entry.term]+entry.aliases {
                guard word.range(of:#"(?i)(?:\bsk-[a-z0-9_-]+|bearer\s+\S+|(?:api[_ -]?key|token)\s*[:=])"#,options:.regularExpression)==nil else {
                    throw Problem(tr("词库中疑似含有密钥，请移除后重试。","A term looks like a credential. Remove it and try again."))
                }
            }
        }
        book=source
    }
    func data()throws->Data {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        let data=try encoder.encode(File(version:1,entries:book.entries))
        guard data.count<=Self.limit else {throw Self.invalid}
        return data
    }
    init(data:Data)throws {
        guard data.count<=Self.limit,let file=try? JSONDecoder().decode(File.self,from:data) else {throw Self.invalid}
        guard file.version==1 else {throw Problem(tr("不支持这个词库版本，请检查文件或更新 WingType。","Unsupported vocabulary version. Check the file or update WingType."))}
        var lines=[String]()
        for entry in file.entries {
            guard lines.count+max(1,entry.aliases.count)<=150 else {
                throw Problem(tr("备份超过 150 行，请先精简。","The backup exceeds 150 vocabulary lines."))
            }
            for item in [entry.term]+entry.aliases {
                guard WordEntry.valid(item),item==WordEntry.cleaned(item) else {throw Self.invalid}
            }
            lines+=entry.lines
        }
        try self.init(WordBook(lines.joined(separator:"\n")))
    }
    init(url:URL)throws {
        guard url.isFileURL,(try url.resourceValues(forKeys:[.isRegularFileKey])).isRegularFile==true else {throw Self.invalid}
        let file=try FileHandle(forReadingFrom:url)
        defer {try? file.close()}
        try self.init(data:file.read(upToCount:Self.limit+1) ?? Data())
    }
    // Preserve local order and spelling. Aliases are intentionally case-sensitive.
    func merging(into local:WordBook)throws->WordBook {
        if let issue=local.issues.first {throw Problem(issue)}
        var entries=local.entries
        for entry in book.entries {
            if let i=entries.firstIndex(where:{$0.term==entry.term}) ?? entries.firstIndex(where:{$0.term.lowercased()==entry.term.lowercased()}) {
                for alias in entry.aliases where !entries[i].aliases.contains(alias) {
                    entries[i].aliases.append(alias)
                }
            } else {entries.append(entry)}
        }
        return try WordBackup(WordBook(entries.flatMap(\.lines).joined(separator:"\n"))).book
    }
}
