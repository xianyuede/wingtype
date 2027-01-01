import SwiftUI
import UniformTypeIdentifiers

private enum WordSheet:Identifiable {
    case edit(WordEntry?), bulk, pack, preview, transfer(WordBackup, String?)
    var id:String {
        switch self {
        case .edit(let item):return "edit:"+(item?.term ?? "")
        case .bulk:return "bulk"
        case .pack:return "pack"
        case .preview:return "preview"
        case .transfer:return "transfer"
        }
    }
}

struct DictionaryPage:View {
    @ObservedObject var model:App
    @State private var query=""
    @State private var sheet:WordSheet?
    @State private var failure:String?
    @State private var resetting=false
    private func backup(){
        do {open(.transfer(try WordBackup(book),nil))}
        catch {failure=error.localizedDescription}
    }
    private func restore(){
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.json]
        panel.allowsMultipleSelection=false
        panel.prompt=tr("预览","Preview")
        panel.begin { result in
            guard result == .OK,let url=panel.url else{return}
            do {open(.transfer(try WordBackup(url:url),model.words))}
            catch let error as Problem {failure=error.localizedDescription}
            catch {failure=tr("无法打开备份，请检查文件权限。","Cannot open this backup. Check file permissions.")}
        }
    }
    private var book:WordBook {WordBook(model.words)}
    private var hints:[String] {Vocabulary(model.words).hints(for:model.engine,enabled:model.cloudTerms)}
    private func open(_ next:WordSheet) {
        guard !model.busy else{return}
        sheet=next
    }
    private func commit(_ raw:String) {
        guard !model.busy else{return}
        model.storeBook(raw)
        query=""
        sheet=nil
    }
    var body:some View {
        let list=book
        let shown=list.entries.filter{$0.matches(WordEntry.cleaned(query))}
        let sent=Set(hints)
        VStack(alignment:.leading,spacing:14){
            Text(tr("收录常用名称和术语，自动统一英文大小写与分词。遇到听错的词，再补充误写。","Save names and terms with their preferred spelling. Add common errors as needed.")).caption()
            HStack(spacing:10){
                Text(query.isEmpty ? tr("\(shown.count) 个词语","\(shown.count) terms"):tr("\(shown.count) / \(list.entries.count) 个词语","\(shown.count) / \(list.entries.count) terms"))
                    .font(.system(size:15,weight:.semibold))
                Spacer()
                HStack(spacing:8){
                    Image(systemName:"magnifyingglass").foregroundColor(subdued)
                    TextField(tr("搜索词语或误写","Search terms or errors"),text:$query).textFieldStyle(.plain)
                    if !query.isEmpty {Button{query=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain)}
                }.padding(.horizontal,11).frame(width:200,height:34).background(surface,in:RoundedRectangle(cornerRadius:10))
                Button{open(.edit(nil))} label:{Label(tr("添加词语","Add term"),systemImage:"plus")}.buttonStyle(Pill(primary:true))
                    .disabled(!list.issues.isEmpty)
            }
            if let issue=list.issues.first {
                Button(issue+tr(" · 打开批量编辑"," · Bulk edit")){open(.bulk)}.buttonStyle(.plain).foregroundColor(.orange)
            }
            if shown.isEmpty {
                VStack(spacing:12){
                    Image(systemName:query.isEmpty ? "character.book.closed":"magnifyingglass").font(.system(size:26))
                    Text(query.isEmpty ? tr("从一个常用词开始","Start with a term you use often"):tr("没有匹配的词语","No matching terms"))
                    if query.isEmpty {Button(tr("导入 AI 开发词包","Import AI glossary")){open(.pack)}.buttonStyle(Pill())}
                }.foregroundColor(subdued).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing:0){
                        ForEach(shown){entry in
                            WordRow(entry:entry,hot:sent.contains(entry.term)){open(.edit(entry))}
                                .disabled(!list.issues.isEmpty)
                            if entry.id != shown.last?.id {Divider().opacity(0.45).padding(.horizontal,15)}
                        }
                    }
                }.background(surface.opacity(0.73),in:RoundedRectangle(cornerRadius:15))
            }
            HStack(spacing:12){
                Button{open(.pack)} label:{Label(tr("AI 开发词包","AI glossary"),systemImage:"shippingbox")}.disabled(!list.issues.isEmpty)
                Text("·").foregroundColor(.gray)
                Button(tr("试试纠错","Test corrections")){open(.preview)}
                Spacer()
                Button(tr("批量编辑","Bulk edit")){open(.bulk)}
                Menu {
                    Button(tr("导出词库…","Export vocabulary…"),action:backup).disabled(list.entries.isEmpty)
                    Button(tr("导入词库…","Import vocabulary…"),action:restore)
                    Divider()
                    if model.previousBook != nil {
                        Button(tr("撤销上次导入或重置","Undo import or reset")){model.undoBookChange();query=""}
                    }
                    Button(tr("恢复初始词库…","Reset to starter terms…")){resetting=true}
                } label:{Label(tr("备份与恢复","Backups"),systemImage:"externaldrive")}
                .menuStyle(.borderlessButton).fixedSize()
            }.buttonStyle(.plain).foregroundColor(lime).font(.system(size:13,weight:.medium))
            HStack {
                VStack(alignment:.leading,spacing:5){
                    Text(tr("云端识别时附带热词","Send terms with cloud audio")+(model.cloudTerms && model.engine.cloud ? tr("   ·   当前可发送 \(sent.count) 个","   ·   \(sent.count) eligible"):"")).font(.system(size:14,weight:.medium))
                    Text(tr("按模型限制优先发送靠前的正确拼写。误写和纠错规则仅在本机使用。","Earlier terms take priority. Misspellings and correction rules stay on this Mac.")).caption()
                }
                Spacer()
                Toggle(tr("云端热词","Cloud terms"),isOn:$model.cloudTerms).labelsHidden().toggleStyle(.switch).tint(lime)
                    .onChange(of:model.cloudTerms){_ in model.save()}
            }.card(14)
        }.disabled(model.busy)
        .alert(tr("词库未更改","No changes made"),isPresented:Binding(get:{failure != nil},set:{if !$0 {failure=nil}})){
            Button(tr("知道了","OK")){}
        } message:{Text(failure ?? "")}
        .alert(tr("恢复初始词库？","Reset vocabulary?"),isPresented:$resetting){
            Button(tr("取消","Cancel"),role:.cancel){}
            Button(tr("恢复初始词库","Reset"),role:.destructive){model.storeBook(Vocabulary.initial,recoverable:true);query=""}
        } message:{Text(tr("将用内置词条替换当前词库和误写。下次编辑或退出前可撤销。","Replace all terms and errors with starter terms. Undo before editing again or quitting."))}
        .sheet(item:$sheet){mode in
            Group {
            switch mode {
            case .edit(let item):WordEditor(book:list,item:item,commit:commit)
            case .transfer(let backup,let source):
                BackupPanel(backup:backup,source:source){raw in
                    guard !model.busy else{return}
                    sheet=nil
                    guard let raw else{return}
                    guard source==model.words else {failure=tr("词库已变化，请重新导入。","Vocabulary changed. Reopen the backup.");return}
                    model.storeBook(raw,recoverable:true)
                    query=""
                }
            default:BookTools(mode:mode,source:model.words,commit:commit)
            }
            }.disabled(model.busy)
        }
    }
}

private struct WordRow:View {
    let entry:WordEntry
    let hot:Bool
    var edit:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:edit){
            HStack(spacing:10){
                Text(entry.term).font(.system(size:15,weight:.medium)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                if !entry.aliases.isEmpty {
                    Image(systemName:"arrow.left").font(.system(size:11)).foregroundColor(.gray)
                    ForEach(entry.aliases.prefix(2),id:\.self){word in
                        Text(word).lineLimit(1).truncationMode(.middle).foregroundColor(subdued)
                            .padding(.horizontal,10).padding(.vertical,4).background(Color.white.opacity(0.07),in:Capsule())
                    }
                    if entry.aliases.count>2 {Text("+\(entry.aliases.count-2)").foregroundColor(.gray)}
                }
                Spacer(minLength:8)
                if hot {Image(systemName:"cloud").font(.system(size:12)).foregroundColor(lime).help(tr("当前模型将收到这个热词","This term is sent to the active model."))}
                Image(systemName:hover ? "pencil":"chevron.right").font(.system(size:12)).foregroundColor(hover ? lime:.gray)
            }.frame(height:46).padding(.horizontal,16).background(Color.white.opacity(hover ? 0.05:0),in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hover=$0}
            .contextMenu{Button(tr("编辑词语","Edit term"),action:edit)}
            .help(([entry.term]+entry.aliases).joined(separator:"   ·   "))
    }
}

private extension View {
    func wordField()->some View {
        textFieldStyle(.plain).font(.system(size:15)).padding(.horizontal,12).frame(height:38)
            .background(ink,in:RoundedRectangle(cornerRadius:9))
    }
    func wordPanel()->some View {
        padding(25).frame(width:482,alignment:.leading).background(surface).foregroundColor(.white)
            .accentColor(lime).preferredColorScheme(.dark)
    }
}
private struct PanelTitle:View {
    var title:String
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        HStack {
            Text(title).font(.system(size:20,weight:.semibold))
            Spacer()
            Button{dismiss()} label:{Image(systemName:"xmark").font(.system(size:15)).foregroundColor(subdued)}.buttonStyle(.plain).help(tr("关闭","Close"))
        }
    }
}

struct WordEditor:View {
    let book:WordBook
    let item:WordEntry?
    let commit:(String)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var term:String
    @State private var aliases:[String]
    @State private var pending=""
    @State private var first=false
    @State private var deleting=false
    @FocusState private var aliasFocused:Bool
    init(book:WordBook,item:WordEntry?,commit:@escaping(String)->Void){
        self.book=book;self.item=item;self.commit=commit
        _term=State(initialValue:item?.term ?? "")
        _aliases=State(initialValue:item?.aliases ?? [])
    }
    private func add(){
        let s=WordEntry.cleaned(pending)
        if !s.isEmpty && !aliases.contains(s) && s != WordEntry.cleaned(term) {aliases.append(s)}
        pending="";aliasFocused=true
    }
    var body:some View {
        let duplicate=book.duplicate(term,except:item?.term)
        let result=Result{try book.updating(WordEntry(term:term,aliases:aliases+[pending]),old:item?.term,first:first)}
        VStack(alignment:.leading,spacing:18){
            PanelTitle(title:item==nil ? tr("添加词语","Add term"):tr("编辑词语","Edit term"))
            VStack(alignment:.leading,spacing:8){
                Text(tr("正确拼写","Correct spelling")).fontWeight(.medium)
                TextField(tr("例如 Claude Code","Example: Claude Code"),text:$term).wordField()
                if let duplicate {Text(tr("已有「\(duplicate.term)」，保存后合并误写，保留已有拼写。","“\(duplicate.term)” already exists. Errors will merge into this spelling.")).caption()}
            }
            VStack(alignment:.leading,spacing:8){
                Text(tr("常见误写   ","Common errors   "))+Text(tr("选填","Optional")).foregroundColor(subdued)
                HStack {
                    TextField(tr("输入听错的写法，回车添加","Type a misspelling and press Return"),text:$pending).wordField().focused($aliasFocused).onSubmit{add()}
                    Button(action:add){Image(systemName:"plus").font(.system(size:16)).frame(width:30,height:32)}
                        .buttonStyle(.plain).disabled(WordEntry.cleaned(pending).isEmpty).help(tr("添加误写","Add error"))
                }
                if !aliases.isEmpty {
                    ScrollView {
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:130),alignment:.leading)],alignment:.leading,spacing:6){
                            ForEach(aliases,id:\.self){word in
                                Button{aliases.removeAll{$0==word}} label:{
                                    HStack(spacing:8){
                                        Text(word).lineLimit(1).truncationMode(.middle)
                                        Image(systemName:"xmark").font(.system(size:10)).foregroundColor(subdued)
                                    }.padding(.horizontal,10).frame(height:27).background(Color.white.opacity(0.08),in:Capsule())
                                }.buttonStyle(.plain).help(tr("移除「\(word)」","Remove “\(word)”"))
                            }
                        }
                    }.frame(height:min(98,CGFloat((aliases.count+2)/3)*33))
                }
                Text(tr("只在本机按原样替换，区分大小写。建议填完整短语，避免误改常用词。","Replacements are local and case-sensitive. Use full phrases to avoid false matches.")).caption()
            }
            if item != nil {Toggle(tr("移到词库首位，优先作为热词","Move to the top for priority"),isOn:$first)}
            if case .failure(let error)=result,!term.isEmpty {
                Text(error.localizedDescription).foregroundColor(.orange).lineLimit(2)
            }
            HStack {
                if item != nil {Button(tr("删除词语","Delete term")){deleting=true}.buttonStyle(.plain).foregroundColor(.red)}
                Spacer()
                Button(tr("取消","Cancel")){dismiss()}.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
                Button(duplicate==nil ? tr("保存","Save"):tr("合并保存","Merge")){
                    if let value=try? result.get(){commit(value)}
                }.buttonStyle(Pill(primary:true)).disabled((try? result.get())==nil).keyboardShortcut("s",modifiers:.command)
            }.padding(.top,5)
        }.wordPanel()
        .alert(tr("删除「\(item?.term ?? "")」及其误写？","Delete “\(item?.term ?? "")” and its errors?"),isPresented:$deleting){
            Button(tr("取消","Cancel"),role:.cancel){}
            Button(tr("删除","Delete"),role:.destructive){
                commit(book.entries.filter{$0.term != item?.term}.flatMap(\.lines).joined(separator:"\n"))
            }
        }
    }
}

private struct BookTools:View {
    let mode:WordSheet
    let source:String
    let commit:(String)->Void
    @State private var text:String
    @State private var confirm=false
    @Environment(\.dismiss) private var dismiss
    init(mode:WordSheet,source:String,commit:@escaping(String)->Void){
        self.mode=mode;self.source=source;self.commit=commit
        _text=State(initialValue:mode.id=="bulk" ? source:"")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            switch mode {
            case .bulk:
                PanelTitle(title:tr("批量编辑","Bulk edit"))
                Text(tr("每行一个正确拼写，或填写「误写 => 正确拼写」。最多 150 行，每项限 60 字。前面的词优先作为热词。","One term or “error => spelling” per line. Up to 150 lines, 60 characters per entry. Earlier terms take priority.")).caption()
                TextEditor(text:$text).scrollContentBackground(.hidden).padding(12).frame(height:220).background(ink,in:RoundedRectangle(cornerRadius:10))
                let issue=WordBook(text).issues.first
                if let issue {Text(issue).foregroundColor(.orange)}
                HStack {
                    Text(tr("\(WordBook(text).entries.count) 个词语","\(WordBook(text).entries.count) terms")).caption()
                    Spacer()
                    Button(tr("取消","Cancel")){dismiss()}.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
                    Button(tr("保存修改","Save changes")){confirm=true}.buttonStyle(Pill(primary:true)).disabled(issue != nil || text==source)
                }.alert(tr("用编辑后的内容更新词库？","Replace vocabulary with these edits?"),isPresented:$confirm){
                    Button(tr("取消","Cancel"),role:.cancel){}
                    Button(tr("保存","Save")){commit(text)}
                }
            case .pack:
                let book=WordBook(source)
                let new=WordBook.pack.filter{book.duplicate($0)==nil}
                let result=Result{try book.addingPack()}
                PanelTitle(title:tr("AI 开发词包","AI glossary"))
                Text(tr("将以下词语放到词库最前，保留已有拼写和误写。不会改变云端热词开关。","Add these terms first, keeping existing spellings and errors. Cloud settings will not change.")).caption()
                Text(WordBook.pack.joined(separator:"    ·    ")).font(.system(size:15,weight:.medium)).lineSpacing(8).padding(15).background(ink,in:RoundedRectangle(cornerRadius:12))
                if case .failure(let e)=result {Text(e.localizedDescription).foregroundColor(.orange)}
                HStack {
                    Text(tr("已有 \(WordBook.pack.count-new.count) 个词语","\(WordBook.pack.count-new.count) already saved")).caption()
                    Spacer()
                    Button(tr("取消","Cancel")){dismiss()}.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
                    Button(new.isEmpty ? tr("置顶词包","Pin glossary"):tr("添加 \(new.count) 个词语","Add \(new.count) terms")){
                        if let raw=try? result.get(){commit(raw)}
                    }.buttonStyle(Pill(primary:true)).disabled((try? result.get())==nil || (try? result.get())==source)
                }
            default:
                PanelTitle(title:tr("试试本地纠错","Test local corrections"))
                TextField(tr("输入一句话，例如用 claude code 写代码","Try a phrase like “use claude code”"),text:$text).wordField()
                Text(text.isEmpty ? tr("仅在本机预览，不会发送给云端模型。","Local preview only. No text is sent to the cloud."):Vocabulary(source).apply(Format.paragraph(text)))
                    .textSelection(.enabled).lineLimit(6).foregroundColor(text.isEmpty ? subdued:lime).frame(minHeight:48,alignment:.topLeading)
                HStack{Spacer();Button(tr("完成","Done")){dismiss()}.buttonStyle(Pill(primary:true)).keyboardShortcut(.cancelAction)}
            }
        }.wordPanel()
    }
}

struct BackupPanel:View {
    let backup:WordBackup
    let source:String?
    let commit:(String?)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var replace=false
    @State private var confirm=false
    @State private var failed=false
    private func export(){
        let panel=NSSavePanel()
        panel.allowedContentTypes=[.json]
        panel.nameFieldStringValue="WingType-Vocabulary.json"
        panel.begin { response in
            guard response == .OK,let url=panel.url else{return}
            do {
                try backup.data().write(to:url,options:.atomic)
                commit(nil)
            } catch {failed=true}
        }
    }
    var body:some View {
        let local=WordBook(source ?? "")
        let result=Result{try source==nil || replace ? backup.book : backup.merging(into:local)}
        let output=try? result.get()
        let changed=output != nil && output?.entries != local.entries
        VStack(alignment:.leading,spacing:16){
            PanelTitle(title:source==nil ? tr("导出词库","Export vocabulary"):tr("导入词库","Import vocabulary"))
            if source != nil {
                Picker("",selection:$replace){
                    Text(tr("合并到当前词库","Merge")).tag(false)
                    Text(tr("从备份恢复","Replace from backup")).tag(true)
                }.labelsHidden().pickerStyle(.segmented)
                Text(replace ? tr("用备份中的词条和顺序替换当前词库。下次编辑或退出前可撤销。","Replace all terms in backup order. Undo before editing again or quitting."):tr("保留已有拼写和顺序，合并误写，新词排在最后。下方预览合并结果。","Preview the result below. Existing spellings and order stay intact. New errors are merged and new terms appended.")).caption()
            } else {
                Text(tr("仅导出下列词条和误写，不含账户设置或听写记录。JSON 文件未加密，请妥善保管。","Only these terms and errors are included. No settings or dictation history. Keep the unencrypted JSON file private.")).caption()
            }
            if let output {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:12){
                        ForEach(output.entries){entry in
                            VStack(alignment:.leading,spacing:4){
                                Text(entry.term).fontWeight(.medium).foregroundColor(local.entries.contains(entry) ? .white:lime)
                                if !entry.aliases.isEmpty {Text(entry.aliases.joined(separator:"  ·  ")).caption()}
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }.padding(14)
                }.frame(height:196).background(ink,in:RoundedRectangle(cornerRadius:12))
                Text(!changed ? tr("词条相同，无需导入。","No changes needed."):tr("共 \(output.entries.count) 个词语，\(output.literal.count) 个误写","\(output.entries.count) terms, \(output.literal.count) errors")).caption()
            } else if case .failure(let error)=result {
                Text(error.localizedDescription).foregroundColor(.orange)
                Text(tr("没有改动当前词库。请先解决冲突或检查容量，再导入。","Nothing changed. Resolve conflicts or check capacity first.")).caption()
            }
            HStack {
                Spacer()
                Button(tr("取消","Cancel")){dismiss()}.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
                if source==nil {
                    Button(tr("选择保存位置…","Save As…"),action:export).buttonStyle(Pill(primary:true))
                } else {
                    Button(replace ? tr("替换词库…","Replace…"):tr("确认合并","Merge")){
                        if replace {confirm=true} else if let output {commit(output.raw)}
                    }.buttonStyle(Pill(primary:true)).disabled(!changed)
                }
            }
        }.wordPanel()
        .alert(tr("替换当前全部词条和误写？","Replace all terms and errors?"),isPresented:$confirm){
            Button(tr("取消","Cancel"),role:.cancel){}
            Button(tr("替换","Replace"),role:.destructive){commit(backup.book.raw)}
        }
        .alert(tr("导出失败，请换一个保存位置。","Export failed. Choose another location."),isPresented:$failed){
            Button(tr("知道了","OK")){}
        }
    }
}
