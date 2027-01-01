import SwiftUI

struct ShortcutControls:View {
    @ObservedObject var model:App
    private var key:String {
        if let draft=model.capture {
            return draft.candidate.map{Shortcut.displayName($0)} ?? tr("请按键","Press a key")
        }
        return model.keyName
    }
    private var hint:String {
        if let draft=model.capture {
            if draft.invalid {return tr("只支持单个功能键，请重试或按 Esc 取消","Use one key. Press Esc to cancel.")}
            return draft.candidate == nil ? tr("单独按下功能键，松开保存 · Esc 取消","Press a single key and release to save. Esc cancels."):tr("松开保存 · Esc 取消","Release to save · Esc to cancel")
        }
        if !model.trusted {return tr("全局使用需要辅助功能授权","Allow Accessibility for global shortcuts.")}
        return model.isolated ? tr("点击右侧按键修改 · 单独按下时生效","Click the key to change it. Press it alone to dictate."):tr("普通监听，前台应用也可能响应","Other apps may also respond.")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                VStack(alignment:.leading,spacing:6) {
                    Text(tr("全局快捷键","Global shortcut")).font(.system(size:15,weight:.semibold))
                    Text(hint).font(.system(size:13))
                        .foregroundColor(model.capture == nil ? subdued:model.capture?.invalid==true ? .orange:lime)
                }
                Spacer()
                Button {
                    if model.capture==nil {model.beginCapture()} else {model.endCapture()}
                } label:{
                    HStack(spacing:10){
                        Image(systemName:"keyboard").font(.system(size:16))
                        Text(key).font(.system(size:16,weight:.semibold,design:.monospaced))
                        Image(systemName:model.capture == nil ? "pencil":"xmark").font(.system(size:11,weight:.semibold)).foregroundColor(subdued)
                    }.padding(.horizontal,16).frame(minWidth:176,minHeight:43)
                    .background(ink,in:RoundedRectangle(cornerRadius:11))
                    .overlay(RoundedRectangle(cornerRadius:11).strokeBorder(model.capture == nil ? .white.opacity(0.14):lime,lineWidth:1.2))
                    .shadow(color:.black.opacity(0.42),radius:0,y:3)
                    .foregroundColor(model.capture == nil ? .white:lime)
                }.buttonStyle(.plain).accessibilityLabel(model.capture == nil ? tr("录入全局快捷键，当前","Record shortcut. Current key: ")+key:tr("取消录入","Cancel recording"))
                    .help(tr("支持左右 Control、Option、Shift、Command、Fn 和 F1–F20。系统占用的按键可能无法录入。","Use either Control, Option, Shift, Command, Fn or F1–F20. Some keys are reserved."))
            }.padding(.horizontal,2)
            HStack(spacing:12){
                mode(false)
                mode(true)
            }.disabled(model.capture != nil)
        }.card(17)
        .onDisappear{model.endCapture()}
    }
    private func mode(_ hold:Bool)->some View {
        let selected=model.hold==hold
        return Button {
            model.hold=hold
            model.save()
        } label:{
            VStack(alignment:.leading,spacing:8){
                HStack(spacing:8){
                    Text(hold ? tr("长按","Hold"):tr("短按","Tap")).font(.system(size:15,weight:.semibold))
                    Spacer()
                    Image(systemName:selected ? "checkmark.circle.fill":"circle")
                        .foregroundColor(selected ? lime:Color(white:0.47)).font(.system(size:17))
                }
                Text(hold ? tr("按住说话，松开结束","Hold to talk, release to finish."):tr("按一下开始，再按一下结束","Tap to start, tap again to stop.")).caption()
            }.padding(.horizontal,16).frame(maxWidth:.infinity,minHeight:79,alignment:.leading)
                .background(selected ? lime.opacity(0.065):ink.opacity(0.55),in:RoundedRectangle(cornerRadius:13))
                .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(selected ? lime.opacity(0.83):Color.white.opacity(0.09),lineWidth:1.2))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
    }
}

struct HistoryList:View {
    @ObservedObject var model:App
    @State private var query=""
    @State private var clear=false
    @State private var expanded:UUID?
    private var filtered:[Dictation]{model.history.filter{$0.matches(query)}}
    private func day(_ date:Date)->String {
        let calendar=Calendar.current
        let prefix=calendar.isDateInToday(date) ? tr("今天   ","Today   "):calendar.isDateInYesterday(date) ? tr("昨天   ","Yesterday   "):""
        return prefix+date.formatted(.dateTime.year().month().day().locale(Locale(identifier:AppLanguage.current.rawValue)))
    }
    var body:some View {
        let list=filtered
        VStack(alignment:.leading,spacing:9){
            HStack(spacing:10){
                Text(tr("最近听写","Recent dictations")).font(.system(size:16,weight:.semibold))
                Text(query.isEmpty ? tr("\(list.count) 条","\(list.count)"):"\(list.count) / \(model.history.count)").caption()
                Spacer()
                HStack(spacing:7){
                    Image(systemName:"magnifyingglass").foregroundColor(subdued)
                    TextField(tr("搜索内容或应用","Search text or app"),text:$query).textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button{query=""} label:{Image(systemName:"xmark.circle.fill").foregroundColor(subdued)}.buttonStyle(.plain)
                    }
                }.padding(.horizontal,11).frame(width:196,height:31).background(surface,in:RoundedRectangle(cornerRadius:9))
                Button(tr("清空","Clear")){clear=true}.buttonStyle(.plain).foregroundColor(subdued)
                    .disabled(model.history.isEmpty || model.busy)
                    .alert(tr("清空全部 \(model.history.count) 条听写记录？","Clear all \(model.history.count) dictations?"),isPresented:$clear){
                        Button(tr("清空","Clear"),role:.destructive){query="";expanded=nil;model.clear()}
                        Button(tr("取消","Cancel"),role:.cancel){}
                    }
            }
            if list.isEmpty {
                VStack(spacing:10){
                    Image(systemName:query.isEmpty ? "waveform":"magnifyingglass").font(.system(size:25,weight:.medium))
                    Text(query.isEmpty ? tr("还没有听写记录","No dictations yet"):tr("没有匹配的记录","No results")).font(.system(size:15,weight:.medium))
                    Text(query.isEmpty ? tr("在任意输入框使用快捷键，或点击上方「试录一段」。","Use your shortcut in a text field or click Try it above."):tr("试试其他关键词或应用名称。","Try another keyword or app name.")).caption()
                }.foregroundColor(subdued).frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(surface.opacity(0.55),in:RoundedRectangle(cornerRadius:15))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:0) {
                            Color.clear.frame(height:1).id("top")
                            ForEach(Array(list.enumerated()),id:\.element.id){i,item in
                                if i==0 || !Calendar.current.isDate(item.source.date,inSameDayAs:list[i-1].source.date){
                                    Text(day(item.source.date)).font(.system(size:12,weight:.medium)).foregroundColor(subdued)
                                        .padding(.top,i==0 ? 3:13).padding(.bottom,6)
                                }
                                HistoryRow(item:item,expanded:expanded==item.id,toggle:{
                                    expanded=expanded==item.id ? nil:item.id
                                },read:{model.readingID=item.id},copy:{model.copy(item.text)}).id(item.id)
                                if i+1<list.count {Divider().opacity(0.32).padding(.leading,48)}
                            }
                        }.padding(.trailing,10)
                    }
                    .onChange(of:list.first?.id){_ in proxy.scrollTo("top",anchor:.top)}
                    .onChange(of:expanded){id in
                        if let id {DispatchQueue.main.async{proxy.scrollTo(id)}}
                    }
                }
            }
            HStack(spacing:6){
                Image(systemName:"lock")
                Text(tr("仅保留本次运行最近 \(RecentDictations.limit) 条，退出即清空","Last \(RecentDictations.limit) this session. Cleared on quit."))
                Spacer()
                if !list.isEmpty {Text(tr("点击记录展开全文","Click to expand"))}
            }.font(.system(size:12)).foregroundColor(.gray)
        }
        .onChange(of:query){_ in expanded=nil}
        .onChange(of:model.history.first?.id){_ in expanded=model.history.first?.quickDraft == nil ? nil:model.history.first?.id}
    }
}

private struct HistoryRow:View {
    let item:Dictation
    let expanded:Bool
    var toggle:()->Void
    var read:()->Void
    var copy:()->Void
    @State private var icon:NSImage?
    @State private var hover=false
    private static let time:DateFormatter={
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX")
        f.dateFormat="HH:mm"
        return f
    }()
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:10){
                Button(action:toggle){
                    HStack(spacing:12){
                        Group{
                            if item.source.bundleID==nil {BrandMark().frame(width:34,height:34)}
                            else if let icon {Image(nsImage:icon).resizable().scaledToFit()}
                            else {Image(systemName:item.source.bundleID==nil ? "waveform":"app").foregroundColor(lime)
                                .font(.system(size:16,weight:.medium)).frame(width:31,height:31).background(ink,in:RoundedRectangle(cornerRadius:8))}
                        }.frame(width:31,height:31)
                        VStack(alignment:.leading,spacing:4){
                            Text(item.text).font(.system(size:14,weight:.medium)).lineLimit(1)
                            HStack(spacing:8){
                                Text(item.source.name).lineLimit(1)
                                if item.edit != .quick {
                                    Text(item.edit.label).foregroundColor(item.edit == .polished ? lime:item.edit == .unchanged ? subdued:.orange)
                                }
                                if (item.edit == .timedOut || item.edit == .failed),let delivery=item.delivery {
                                    Text(delivery).lineLimit(1).foregroundColor(subdued)
                                }
                                if item.needsReview {Text(tr("请核对","Review")).foregroundColor(.orange)}
                            }.font(.system(size:12)).foregroundColor(subdued)
                        }
                        Spacer(minLength:2)
                        Text(Self.time.string(from:item.source.date)).font(.system(size:12).monospacedDigit()).foregroundColor(subdued)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button(action:read){
                    Label(item.hasPair ? tr("对比","Compare"):tr("全文","Read"),systemImage:item.hasPair ? "rectangle.split.2x1":"arrow.up.left.and.arrow.down.right")
                        .font(.system(size:12,weight:.medium)).fixedSize()
                        .padding(.horizontal,9).frame(height:26)
                        .background((item.hasPair ? lime:Color.white).opacity(0.075),in:Capsule())
                }.buttonStyle(.plain).foregroundColor(item.hasPair ? lime:subdued)
                    .help(tr("放大阅读全文","Read in the full window"))
                Button(action:copy){
                    Image(systemName:"doc.on.doc").font(.system(size:13))
                        .frame(width:25,height:30).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundColor(hover ? lime:subdued).help(tr("复制这条听写","Copy this dictation")).accessibilityLabel(tr("复制听写","Copy dictation"))
            }.frame(height:51)
            if expanded {
                VStack(alignment:.leading,spacing:9){
                    if let original=item.original {
                        DisclosureGroup(tr("原始转写","Original transcript")) {
                            Text(verbatim:original).textSelection(.enabled).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
                        }
                    }
                    if let quick=item.quickDraft {
                        Text(tr("快速稿","Quick draft")).caption()
                        Text(verbatim:quick).textSelection(.enabled).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
                        Text(item.edit.label).caption()
                    }
                    Text(item.text).textSelection(.enabled).lineSpacing(5).font(.system(size:15))
                        .fixedSize(horizontal:false,vertical:true)
                    if let rejected=item.rejected {
                        DisclosureGroup(tr("未采用的 AI 建议 · 请核对","Rejected AI suggestion · Review first")){
                            Text(verbatim:rejected).textSelection(.enabled).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
                        }.foregroundColor(.orange)
                    }
                    Text(item.engine.title+"   ·   "+item.report).caption()
                        .fixedSize(horizontal:false,vertical:true)
                }.padding(.leading,43).padding(.trailing,12).padding(.bottom,15)
            }
        }.padding(.horizontal,6).background(Color.white.opacity(expanded ? 0.06:hover ? 0.035:0),in:RoundedRectangle(cornerRadius:10))
            .onHover{hover=$0}
            .onAppear{
                if icon==nil,let id=item.source.bundleID,let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:id){
                    icon=NSWorkspace.shared.icon(forFile:url.path)
                }
            }
    }
}

private extension Dictation {
    var hasPair:Bool {rejected != nil || quickDraft != nil || original != nil}
}

// The reader occupies the main window, preserving the search and scroll position underneath.
struct DictationReader:View {
    let item:Dictation
    let copy:(String)->Void
    let close:()->Void
    @State private var size:CGFloat=16
    private var suggested:Bool {item.rejected != nil}
    private var reference:String? {
        if suggested {return item.text}
        return item.quickDraft ?? item.original
    }
    private var sourceTitle:String {
        item.quickDraft == nil && !suggested ? tr("原始转写","Original"):tr("快速稿","Quick draft")
    }
    private var footnote:String {
        guard let rejected=item.rejected else{return item.engine.title}
        let why=PolishGuard.reason(rejected,for:item.text) ?? tr("请核对建议","Review suggested changes")
        return why+tr(" · 已保留快速稿"," · Quick draft kept")
    }
    private var resultTitle:String {
        if suggested {return tr("AI 建议 · 未采用","AI suggestion · Not used")}
        if item.edit == .polished {return tr("AI 润色稿","AI polish")}
        return tr("听写结果","Dictation")
    }
    private func pane(_ title:String,_ value:String,_ tint:Color)->some View {
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:9) {
                Text(title).font(.system(size:15,weight:.semibold)).foregroundColor(tint)
                Text(tr("\(value.count) 字","\(value.count) chars")).font(.system(size:12).monospacedDigit()).foregroundColor(subdued)
                Spacer()
                Button{copy(value)}label:{
                    Label(tr("复制","Copy"),systemImage:"doc.on.doc").font(.system(size:13,weight:.medium))
                }.buttonStyle(.plain).foregroundColor(subdued).accessibilityLabel(tr("复制","Copy ")+title)
            }.padding(.horizontal,20).frame(height:50)
            Divider().opacity(0.5)
            ScrollView {
                Text(verbatim:value).font(.system(size:size)).lineSpacing(size*0.55)
                    .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.topLeading)
                    .padding(.horizontal,20).padding(.vertical,17)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.background(surface,in:RoundedRectangle(cornerRadius:14))
        .overlay(RoundedRectangle(cornerRadius:14).stroke(Color.white.opacity(0.06)))
    }
    var body:some View {
        VStack(spacing:16) {
            HStack(spacing:14){
                Button(action:close){Label(tr("返回","Back"),systemImage:"chevron.left")
                    .font(.system(size:14,weight:.medium)).padding(.horizontal,13).frame(height:31)
                    .background(Color.white.opacity(0.07),in:Capsule())
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                Text(item.hasPair ? tr("全文对比","Compare"):tr("听写全文","Full text"))
                    .font(.system(size:22,weight:.semibold))
                Text(item.source.name).font(.system(size:13)).foregroundColor(subdued).lineLimit(1)
                Spacer()
                HStack(spacing:10) {
                    Button{size-=1}label:{Image(systemName:"textformat.size.smaller").frame(width:28,height:26)}
                        .disabled(size<=13).help(tr("缩小字号","Smaller text"))
                    Text("\(Int(size))").font(.system(size:13).monospacedDigit())
                    Button{size+=1}label:{Image(systemName:"textformat.size.larger").frame(width:28,height:26)}
                        .disabled(size>=23).help(tr("放大字号","Larger text"))
                }.buttonStyle(.plain).padding(.horizontal,6).frame(height:32)
                    .background(Color.white.opacity(0.07),in:Capsule())
            }
            HStack(alignment:.top,spacing:14) {
                if let reference {pane(sourceTitle,reference,Color(white:0.84))}
                pane(resultTitle,item.rejected ?? item.text,suggested ? .orange:lime)
            }
            HStack(spacing:8){
                Image(systemName:suggested ? "exclamationmark.circle":"waveform")
                Text(footnote)
                Spacer()
                Text(tr("Esc 返回","Esc to go back"))
            }.font(.system(size:12)).foregroundColor(subdued)
        }.padding(.horizontal,26).padding(.top,42).padding(.bottom,19)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(ink).ignoresSafeArea()
            .foregroundColor(Color(white:0.95)).preferredColorScheme(.dark)
    }
}
