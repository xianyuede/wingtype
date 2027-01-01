import SwiftUI
import AppKit

private struct ModelIcon:View {
    let provider:Provider?
    var body:some View {
        let color:Color=provider == .deepseek ? Color.indigo:provider == .aliyun ? Color(red:1,green:0.59,blue:0.27) : provider == .volcano ? Color(red:0.39,green:0.73,blue:1) : Color(white:0.8)
        Image(systemName:provider == .deepseek ? "text.bubble.fill":provider == .aliyun ? "cloud.fill" : provider == .volcano ? "flame.fill" : "apple.logo")
            .font(.system(size:19,weight:.medium)).foregroundColor(color).frame(width:37,height:37)
            .background(color.opacity(0.11),in:RoundedRectangle(cornerRadius:11))
    }
}

private struct Recommendation:View {
    var body:some View {
        Text(tr("推荐","Recommended")).font(.system(size:11,weight:.medium))
            .padding(.horizontal,7).padding(.vertical,3).foregroundColor(lime)
            .background(lime.opacity(0.10),in:Capsule()).fixedSize()
    }
}

struct ModelCenter:View {
    @ObservedObject var model:App
    @State private var sheet:Provider?
    @State private var showLocal=false
    private var m:App {model}
    @State private var preferred:Engine?
    private func request(_ engine:Engine){
        if let provider=engine.provider,m.keys[provider]?.usable != true {
            preferred=engine;openText=false;sheet=provider
            return
        }
        m.selectSpeech(engine)
    }
    @State private var openText=false
    var body:some View {
        ScrollView(showsIndicators:false) {
          VStack(alignment:.leading,spacing:10) {
            VStack(spacing:7){
                HStack {
                    Label(tr("默认语音识别模型","Default speech model"),systemImage:"waveform")
                    Spacer()
                    ChoiceMenu(title:tr("默认语音识别模型","Default speech model"),value:m.engine.title,
                           symbol:m.engine.cloud ? "cloud.fill":"apple.logo") {
                        ForEach(Engine.allCases){ e in
                            let title=e.title+(e == .streaming ? tr(" · 推荐"," · Recommended"):"")
                            Button {request(e)} label:{
                                if let p=e.provider,m.keys[p]?.usable != true {
                                    Text(title+tr(" · 去配置"," · Set up"))
                                } else if e==m.engine {Label(title,systemImage:"checkmark")}
                                else {Text(title)}
                            }
                        }
                    }
                }
                Divider()
                HStack {
                    Label(tr("默认润色模型","Default text model"),systemImage:"wand.and.stars")
                    Spacer()
                    ChoiceMenu(title:tr("默认润色模型","Default text model"),value:m.textModel?.title ?? tr("未选择","Not selected"),symbol:"text.alignleft"){
                        Button(tr("未选择","None")){m.chooseText(nil)}
                        ForEach(TextModel.allCases){ t in
                            let available=m.keys[t.provider]?.usable == true
                            let title=t.title+(t == .qwen ? tr(" · 推荐"," · Recommended"):"")
                            Button {
                                if available {m.chooseText(t)}
                                else {preferred=nil;openText=true;sheet=t.provider}
                            } label:{
                                if t==m.textModel && available {Label(title,systemImage:"checkmark")}
                                else {Text(title+(available ? "":tr(" · 去配置"," · Set up")))}
                            }
                        }
                    }
                }
            }.font(.system(size:15,weight:.semibold)).card(12)
            group(tr("云端服务商","Cloud providers"),tr("切换语音模型时检测连接，不发送音频或热词","Checks on switch send no audio or vocabulary"))
            VStack(spacing:6){
                ForEach(Provider.allCases){ p in
                    if p != .aliyun {Divider()}
                    providerCard(p)
                }
            }.card(11)
            group(tr("本地模型","Local models"),tr("离线识别","Offline recognition"))
            localCard
            Text(tr("云端听写和试录会向所选服务商发送音频","Cloud dictation and previews send audio to your provider") + (m.cloudTerms ? tr("和个人热词"," and vocabulary terms"):"") + tr("，润色另发本句文字，可能计费。",". Polish sends text separately. Fees may apply.")).caption()
          }.padding(.bottom,6)
        }.disabled(m.busy)
        .sheet(isPresented:$showLocal){LocalModelSheet(model:m)}
        .sheet(item:$sheet){p in
            ProviderSheet(model:m,provider:p,textFirst:openText,preferred:preferred)
        }
    }
    private func group(_ name:String,_ sub:String)->some View{
        HStack {Text(name).font(.system(size:16,weight:.semibold));Spacer();Text(sub).caption()}.sectionHeading()
    }
    private func providerCard(_ p:Provider)->some View {
        let state=m.keys[p] ?? .checking
        let text=TextModel.offered(by:p)
        return Button{preferred=nil;openText=p == .deepseek;sheet=p} label:{
            HStack(spacing:11){
                ModelIcon(provider:p)
                Text(p.title).font(.system(size:14,weight:.semibold))
                if !p.models.isEmpty {role(tr("语音","Speech"),m.engine.provider==p)}
                if text != nil {role(tr("润色","Polish"),m.textModel?.provider==p)}
                Spacer(minLength:2)
                if p == m.engine.provider {SignalLabel(signal:m.speechSignal(m.engine),dotOnly:true)}
                else if state == .blocked {Circle().fill(Color.yellow).frame(width:6,height:6)}
                Text(state.usable ? tr("已配置","Configured"):state.description).font(.system(size:12)).foregroundColor(subdued)
                Image(systemName:"chevron.right").font(.system(size:10)).foregroundColor(subdued)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func role(_ title:String,_ active:Bool)->some View {
        Text(title).font(.system(size:11,weight:.medium)).foregroundColor(active ? lime:subdued)
            .padding(.horizontal,8).padding(.vertical,4)
            .background(active ? lime.opacity(0.09):Color.white.opacity(0.05),in:Capsule())
    }

    private var localCard:some View {
        let e=Engine.system
        return Button{showLocal=true}label:{
            HStack(spacing:10){
                ModelIcon(provider:nil)
                VStack(alignment:.leading,spacing:5){
                    Text(e.title).font(.system(size:14,weight:.semibold))
                    Text(e.note).font(.system(size:12)).foregroundColor(subdued)
                }
                Spacer()
                if e==m.engine {Text(tr("默认","Default")).font(.system(size:11)).foregroundColor(subdued)}
                Text(m.speechSignal(e).title).font(.system(size:12)).foregroundColor(subdued).fixedSize()
                Image(systemName:"chevron.right").font(.system(size:10)).foregroundColor(subdued)
            }.card(11).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct ProviderSheet:View {
    @ObservedObject var model:App
    let provider:Provider
    @Environment(\.dismiss) private var dismiss
    @State private var draft=""
    @State private var replacement=""
    @State private var editing=false
    @State private var writing=false
    @State private var advanced=false
    @State private var savingMessage=""
    @State private var error=false
    @State private var selected:Engine
    @State private var manualCheck:SpeechCheck?
    private var probe:SpeechCheck? {manualCheck === m.pendingCheck ? manualCheck:nil}
    @State private var phase=""
    @State private var reading:UUID?
    @State private var confirmation:Action?
    private enum Action:String,Identifiable {
        case remove,discard
        var id:String {rawValue}
    }
    @State private var textJob:PolishJob?
    @State private var tutorial=false
    @State private var textRole:Bool
    init(model:App,provider:Provider,textFirst:Bool=false,preferred:Engine?=nil,showTutorial:Bool=false){
        _tutorial=State(initialValue:provider == .aliyun && showTutorial)
        _textRole=State(initialValue:provider == .deepseek || (provider == .aliyun && textFirst))
        self.model=model;self.provider=provider
        _draft=State(initialValue:model.workspace)
        _advanced=State(initialValue:!model.workspace.isEmpty)
        let fallback=model.engine.provider==provider ? model.engine:(provider == .aliyun ? .streaming:.doubao)
        _selected=State(initialValue:preferred.flatMap{$0.provider==provider ? $0:nil} ?? fallback)
    }
    private var m:App {model}
    private var ali:Bool {provider == .aliyun}
    private var state:Vault.State {m.keys[provider] ?? .checking}
    private var saved:Bool {state.usable}
    private var host:String {ali && advanced ? draft : ""}
    private var dirty:Bool { !replacement.isEmpty || (ali && (host != m.workspace || (advanced && draft.isEmpty))) }
    private var canUse:Bool {saved && textJob==nil && !writing && !dirty && probe == nil && reading == nil && !m.busy && !editing}
    private var report:App.Report? {m.reports[selected]}
    private func close(){
        stopTest();replacement="";dismiss()
    }
    private func save(){
        let key=replacement.trimmingCharacters(in:.whitespacesAndNewlines)
        let address=host
        guard !writing,!m.busy else{return}
        guard !ali || ((!advanced || !address.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) && Wire.normalize(address) != nil)
        else {error=true;savingMessage=tr("请填写有效的北京 API Host 或 llm- 业务空间 ID","Enter a valid Beijing API host or llm- workspace ID.");return}
        if key.isEmpty {
            guard saved && !editing else{error=true;savingMessage=tr("请输入 API Key","Enter an API key.");return}
            do {
                try m.updateSettings(provider,host:address)
                savingMessage=tr("站点已保存 · API Key 未改动","Site saved. API key unchanged.")
                draft=m.workspace;error=false
            } catch let issue {error=true;savingMessage=issue.localizedDescription}
            return
        }
        writing=true;m.controller.savingProvider=true
        m.controller.credentials.write(provider,key:key){result in
            writing=false;m.controller.savingProvider=false
            do {
                let preserved=try result.get()
                try m.updateSettings(provider,host:address)
                m.applyKeyDefaults(for:provider)
                savingMessage=preserved ? tr("已保存新密钥，旧条目已保留","New key saved. Previous entry retained."):tr("已保存到钥匙串，重启后仍可使用","Saved to Keychain for future sessions.")
                editing=false;replacement="";draft=m.workspace;error=false
            } catch let issue {error=true;savingMessage=issue.localizedDescription}
        }
    }
    private func retry(){
        let id=UUID()
        reading=id;phase=tr("检查钥匙串…","Checking Keychain…")
        m.controller.credentials.fetch(provider,retry:true){result in
            guard reading == id else{return}
            reading=nil;phase=""
            do {
                _=try result.get()
                m.clearReports(provider)
                savingMessage=tr("已恢复，可以继续使用","Access restored.");error=false
                if m.engine.provider==provider {m.status=m.engine.title+tr(" · 已就绪"," · Ready")}
            } catch let issue {error=true;savingMessage=issue.localizedDescription}
        }
    }
    private func remove(){
        guard !m.busy,!writing else{return}
        writing=true;m.controller.savingProvider=true
        m.controller.credentials.write(provider,key:nil){result in
            writing=false;m.controller.savingProvider=false
            do {
                _=try result.get()
                m.afterRemoval(provider)
                editing=false;replacement="";error=false;draft=m.workspace
                savingMessage=tr("当前密钥已移除","API key removed.")
            } catch let issue {error=true;savingMessage=issue.localizedDescription}
        }
    }
    private func testConnection(){
        guard canUse,m.pendingCheck?.engine != selected else{return}
        m.checkSpeech(selected)
        if m.pendingCheck?.engine == selected {manualCheck=m.pendingCheck}
    }
    private var testHint:String {
        if state == .blocked {
            return tr("钥匙串暂不可读，请先重试读取。无需删除原密钥。","Keychain unavailable. Retry access before replacing the key.")
        }
        if !saved {
            return tr("保存配置后可测试连接。测试连接不发送音频。","Save to enable connection tests. Tests send no audio.")
        }
        if selected != m.engine {
            let data = m.cloudTerms ? tr("音频和个人热词","audio and vocabulary terms"):tr("音频","audio")
            let tip=tr("设为默认后，听写和试录会向\(provider.title)发送\(data)，可能计费。","Dictation and previews will send \(data) to \(provider.title). Fees may apply.")
            return tip + (ali && selected == .streaming && !m.usingRecommended ? tr("推荐组合也选中 Qwen Flash，润色需单独开启。"," Use both also selects Qwen Flash. Enable polish separately."):"")
        }
        if report?.ok == false {
            return tr("排查时仅分享模型名和错误码，请勿提供密钥、录音或听写正文。","For support, share only the model and error code. Keep keys, audio and transcripts private.")
        }
        if ali && selected == .streaming && !m.usingRecommended {
            return tr("推荐组合会同时选中千问 3.1 Streaming 和 Qwen Flash。测试连接不发送音频。","Use both selects Qwen 3.1 Streaming and Qwen Flash. Connection tests send no audio.")
        }
        return tr("连接测试不发送音频。去听写页点「试录一段」才开始录音，云端服务可能计费。","Connection sends no audio. Press Try it on the Dictation page to record. Cloud fees may apply.")
    }
    private var textOption:TextModel? {TextModel.offered(by:provider)}
    private func stopTest(){
        if probe != nil {m.cancelCheck()}
        reading=nil;manualCheck=nil;textJob?.cancel();textJob=nil;phase=""
    }
    private func testText(_ text:TextModel,batch:Bool=false,long:Bool=false,times:[Int]=[],fallbacks:Int=0,changed:Int=0){
        guard canUse,text.provider==provider else{return}
        let job=PolishJob()
        textJob=job;phase=tr("正在测试润色…","Testing text model…")
        let samples=long ? TextModel.passages:(batch ? TextModel.samples:[TextModel.sample])
        phase+=" \(times.count+1) / \(samples.count)"
        let sample=samples[times.count]
        job.run(text,text:sample,workspace:m.workspace,credentials:m.controller.credentials,
                budget:TextModel.diagnosticBudget(for:sample)){[weak job] result,ms in
            guard let job,textJob===job else{return}
            textJob=nil;phase=""
            switch result {
            case .success(let value):
                let elapsed=times+[ms]
                let draft=samples[times.count]
                let decision=PolishGuard.resolve(value,for:draft)
                let used=decision.edit == .polished
                let count=fallbacks+(!used && value != draft ? 1:0)
                let edits=changed+(used ? 1:0)
                if batch && elapsed.count<samples.count && !m.busy {
                    testText(text,batch:true,long:long,times:elapsed,fallbacks:count,changed:edits)
                    return
                }
                let summary=batch ? (long ? tr("长段 · ","Long · "):"")+TextModel.summary(elapsed)+tr(" · AI 修改 \(edits) · 未采用 \(count)"," · Edited \(edits) · Rejected \(count)") :
                    "\(ms) ms · "+decision.edit.label+" · "+decision.text
                m.textReports[text]=App.Report(ok:true,text:summary,tested:true)
            case .failure(let issue):
                m.textReports[text]=App.Report(ok:false,text:"\(times.count+1)/\(samples.count) · "+issue.localizedDescription,tested:true)
            }
        }
    }
    private func textSection(_ text:TextModel)->some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                Image(systemName:"wand.and.stars").foregroundColor(lime)
                Text(text.title).fontWeight(.semibold)
                if text == .qwen {Recommendation()}
                Text(tr("非思考模式","Thinking off")).foregroundColor(subdued)
                Spacer()
                if text == m.textModel {Text(tr("默认润色","Default text")).foregroundColor(lime)}
            }.card(13)
            Text(tr("测试原句","Test sentence")).fontWeight(.medium)
            Text(TextModel.sample).caption().fixedSize(horizontal:false,vertical:true)
            if let report=m.textReports[text],saved,!dirty,!editing,textJob==nil {
                Text(report.text).font(.system(size:13)).foregroundColor(report.ok ? lime:.orange)
                    .lineLimit(3).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            HStack{
                if textJob != nil || reading != nil {
                    ProgressView().controlSize(.small)
                    Text(phase)
                    Spacer()
                    Button(tr("取消测试","Cancel test")){stopTest()}.buttonStyle(Pill())
                } else {
                    Button(tr("测试润色","Test polish")){testText(text)}.buttonStyle(Pill()).disabled(!canUse)
                    Button(tr("短句 ×5","Short ×5")){testText(text,batch:true)}.buttonStyle(Pill()).disabled(!canUse)
                    Button(tr("长段 ×5","Long ×5")){testText(text,batch:true,long:true)}.buttonStyle(Pill()).disabled(!canUse)
                    Spacer()
                    Button(m.textModel==text ? tr("已设为默认","Default"):tr("设为默认润色模型","Set as default text model")){
                        m.chooseText(text);close()
                    }.buttonStyle(Pill(primary:true)).disabled(!canUse || m.textModel==text)
                }
            }
            Text(tr("测试发送上方原句，短句或长段测速各发 5 条内置样本，可能计费。不会发送听写历史。","Tests send one example or five built-in samples. No history is sent. Fees may apply.")).caption().fixedSize(horizontal:false,vertical:true)
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:ali && advanced ? 9:13){
            HStack(spacing:12){
                ModelIcon(provider:provider)
                Text(provider.title).font(.system(size:20,weight:.semibold))
                Text(textRole ? tr("文本润色","Text polish"):tr("实时流式","Streaming")).font(.system(size:11,weight:.medium)).foregroundColor(lime)
                    .padding(.horizontal,8).padding(.vertical,4).background(lime.opacity(0.1),in:Capsule())
                if ali {
                    Button(tutorial ? tr("返回配置","Back to setup"):tr("接入教程","Setup guide")){tutorial.toggle()}
                        .buttonStyle(.plain).foregroundColor(lime).disabled(writing || probe != nil || reading != nil || textJob != nil)
                } else {
                    Link(tr("接入教程 ↗","Setup guide ↗"),destination:URL(string:provider.guide)!).foregroundColor(lime)
                }
                Spacer()
                Button{if dirty {confirmation = .discard} else {close()}}label:{
                    Image(systemName:"xmark.circle.fill").font(.system(size:20)).foregroundColor(subdued)
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction).disabled(writing)
            }
            if tutorial {
                BailianTutorial().padding(.vertical,12)
            } else {
                settings
            }
        }.padding(ali && advanced ? 13:18).frame(width:558).background(ink).foregroundColor(.white).font(.system(size:13))
        .preferredColorScheme(.dark).interactiveDismissDisabled(dirty || writing || probe != nil || reading != nil || textJob != nil)
        .onDisappear{
            stopTest();replacement=""
        }
        .alert(item:$confirmation){action in
            switch action {
            case .discard:return Alert(title:Text(tr("放弃未保存的配置？","Discard unsaved changes?")),primaryButton:.destructive(Text(tr("放弃","Discard"))){close()},secondaryButton:.cancel(Text(tr("继续编辑","Keep editing"))))
            case .remove:return Alert(title:Text(tr("移除","Remove ")+provider.title+tr("当前密钥？"," API key?")),message:Text(tr("共用此密钥的模型将不可用。语音将切回本机，相关 AI 润色会关闭。","Models using this key will be unavailable. Affected speech switches to local. AI Polish turns off for this key.")),primaryButton:.destructive(Text(tr("移除","Remove "))){remove()},secondaryButton:.cancel(Text(tr("取消","Cancel"))))
            }
        }
    }
    @ViewBuilder private var settings:some View {
        if ali {
            HStack {
                Label(tr("API 站点","API site"),systemImage:"globe").fontWeight(.medium)
                Spacer()
                let standard=tr("中国站（北京）","China (Beijing)")
                let dedicated=tr("中国站（北京）· 专属域名","Beijing · Dedicated")
                ChoiceMenu(title:tr("API 站点","API site"),value:advanced ? dedicated:standard,symbol:"network") {
                    Button(standard){advanced=false}
                    Button(dedicated){advanced=true}
                }
                .onChange(of:advanced){_ in savingMessage=""}
            }.disabled(m.busy || writing || probe != nil || reading != nil || textJob != nil)
        }
        config.disabled(writing || probe != nil || reading != nil || state == .checking || textJob != nil)
        if ali {
            Picker(tr("用途","Use"),selection:$textRole) {
                Text(tr("语音识别","Speech recognition")).tag(false)
                Text(tr("文本润色","Text polish")).tag(true)
            }.labelsHidden().pickerStyle(.segmented)
                .disabled(writing || probe != nil || reading != nil || textJob != nil)
        }
        if textRole,let text=textOption {textSection(text)} else {
        VStack(alignment:.leading,spacing:9){
            HStack{
                Text(tr("选择模型","Choose model")).font(.system(size:14,weight:.semibold))
                Spacer()
                if selected == .message {
                    Toggle(tr("原生润色","Native cleanup"),isOn:$model.polish).toggleStyle(.switch).controlSize(.small).tint(lime)
                        .onChange(of:m.polish){_ in m.save()}.help(tr("仅用于快速模式的千问 Message，自动保存。测试使用原始转写。","Only for Qwen Message in Quick mode. Tests use raw text."))
                }
            }
            ForEach(provider.models){e in
                Button{selected=e} label:{
                    HStack(spacing:10){
                        Image(systemName:e==selected ? "checkmark.circle.fill":"circle").foregroundColor(e==selected ? lime:subdued)
                        Text(e.title).font(.system(size:13,weight:.medium))
                        if e == .streaming {Recommendation()}
                        ViewThatFits(in:.horizontal) {
                            Text(e.note).font(.system(size:12)).foregroundColor(subdued).fixedSize()
                            Color.clear.frame(width:0,height:0)
                        }.layoutPriority(-1)
                        Spacer(minLength:0)
                        if saved,!editing,!dirty,let item=m.reports[e] {
                            Text(item.speechStatus).font(.system(size:11,weight:.medium))
                                .foregroundColor(item.ok ? (item.tested ? lime:subdued):.orange).fixedSize()
                        }
                        if m.engine == e {Text(tr("当前默认","Default")).foregroundColor(lime)}
                    }.frame(height:34).padding(.horizontal,10).background(e==selected ? lime.opacity(0.09) : Color.white.opacity(0.035),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
                }.buttonStyle(.plain).help(e.rawValue)
            }
        }.disabled(m.busy || writing || probe != nil || reading != nil || textJob != nil)
        Divider()
        HStack(spacing:10){
            if probe != nil || reading != nil {
                ProgressView().controlSize(.small)
                Text(probe == nil ? phase:tr("检测连接中…","Connecting…")).foregroundColor(lime)
                Spacer()
                Button(tr("取消测试","Cancel test")){stopTest()}.buttonStyle(Pill())
            } else {
                Button(tr("测试连接","Connection test")){testConnection()}.buttonStyle(Pill()).disabled(!canUse || m.pendingCheck?.engine==selected)
                if selected==m.engine {
                    Button(tr("去试录","Go to dictation")){close();m.page=0}.buttonStyle(Pill()).disabled(!canUse)
                }
                Spacer()
                if ali && saved && !m.usingRecommended && selected == .streaming {
                    Button(tr("使用推荐组合","Use both")){if canUse {m.selectSpeech(.streaming);m.chooseText(.qwen);close()}}
                        .buttonStyle(Pill()).disabled(!canUse)
                }
                Button(selected==m.engine ? tr("已设为默认","Default"):tr("设为默认","Set default")){if canUse {m.selectSpeech(selected)}}
                    .buttonStyle(Pill(primary:true)).disabled(!canUse || selected==m.engine)
            }
        }
        if m.pendingCheck?.engine==selected {
            Text(tr("正在测试连接，不发送音频或热词…","Checking connection without audio or vocabulary…")).caption()
        } else if let result=report,saved,!dirty,!editing,probe==nil,reading==nil {
            Text(result.text).font(.system(size:12)).lineLimit(2).foregroundColor(result.ok ? lime:.orange)
                .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
        }
        Text(m.busy ? tr("正在听写 · 使用已保存的默认模型，结束后可修改配置。","Using the saved model. Edit after dictation.") : (dirty || editing ? tr("保存后生效。听写使用当前已保存的配置。","Save to apply changes. Dictation uses the saved settings.") : testHint))
            .font(.system(size:12)).foregroundColor(dirty || editing ? .orange:subdued)
            .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
        }
    }
    private var config:some View {
        VStack(alignment:.leading,spacing:11){
            HStack{
                Text("API Key").fontWeight(.medium)
                Text(state.description).font(.system(size:12)).foregroundColor(saved ? lime:subdued)
                Spacer()
                if writing {ProgressView().controlSize(.small)}
                else if m.busy {Text(tr("正在听写","Listening")).foregroundColor(lime)}
                else if state == .blocked && replacement.isEmpty {
                    Button(tr("重试读取","Retry")){retry()}.buttonStyle(.plain).foregroundColor(lime)
                } else if saved {
                    Button(editing ? tr("取消更换","Cancel"):tr("更换","Replace")){editing.toggle();replacement="";savingMessage=""}.buttonStyle(.plain)
                    if !editing {Button(tr("移除","Remove ")){confirmation = .remove}.buttonStyle(.plain).foregroundColor(subdued)}
                }
            }
            if state == .blocked {
                Text(tr("请先重试。若开发版更新后仍无法读取，请重新粘贴 Key，旧条目会保留。","Try again. If a development update blocked access, paste your key again. The old entry stays intact."))
                    .font(.system(size:12)).foregroundColor(.orange).fixedSize(horizontal:false,vertical:true)
            }
            if (!saved && state != .checking) || editing {
                SecureField(tr("输入","Enter ")+provider.title+" API Key",text:$replacement)
                    .textFieldStyle(.plain).padding(9).background(ink,in:RoundedRectangle(cornerRadius:7))
                    .onChange(of:replacement){if !$0.isEmpty {savingMessage=""}}
            }
            if ali && (!saved || editing) && state != .checking && m.needsSpeechDefault {
                Text(tr("保存后默认使用千问 Streaming，听写音频将发送至百炼，可能计费。","Saving sets Qwen Streaming as default. Dictation sends audio to Alibaba Cloud and may incur fees."))
                    .font(.system(size:12)).foregroundColor(subdued).fixedSize(horizontal:false,vertical:true)
            }
            if ali && advanced {
                TextField(tr("粘贴百炼控制台的 API Host 或 llm- 开头的空间 ID","Paste the API host or llm- workspace ID"),text:$draft)
                    .textFieldStyle(.plain).padding(9).background(ink,in:RoundedRectangle(cornerRadius:7))
                    .onChange(of:draft){_ in savingMessage=""}
            }
            HStack(spacing:8){
                Text(!savingMessage.isEmpty ? savingMessage : (ali ? (advanced ? tr("仅在有专属域名时填写。只改站点无需重填 Key。","Only for dedicated hosts. No need to re-enter the key."): (m.legacyHost ? tr("旧 ID 格式不匹配，已改用北京通用地址。","Legacy ID not recognized. Using the default Beijing site."):tr("默认站点只需填写北京地域的 API Key。","Use an API key from the Beijing region."))) : provider == .deepseek ? tr("使用 DeepSeek 开放平台的 API Key。","Use your DeepSeek API key."): tr("开通豆包流式识别 2.0 小时版后填写密钥。","Enable Doubao Streaming 2.0 (hourly) before entering the key.")))
                    .font(.system(size:12)).foregroundColor(error && !savingMessage.isEmpty ? .orange:subdued).fixedSize(horizontal:false,vertical:true)
                Spacer()
                if dirty || editing || !saved {Button(writing ? tr("保存中…","Saving…") : (saved && !editing ? tr("保存站点","Save site") : tr("保存配置","Save"))){save()}.buttonStyle(Pill(primary:dirty)).disabled(m.busy || !dirty)}
            }
        }.card(14)
    }
}

extension SpeechSignal {
    var color:Color {good ? lime : (warning ? .yellow:subdued)}
    var needsKeyboard:Bool {self == .dictation || self == .language || self == .unavailable}
}

struct SignalLabel:View {
    let signal:SpeechSignal
    var dotOnly=false
    var body:some View {
        HStack(spacing:6) {
            if signal == .checking {ProgressView().controlSize(.mini)}
            else {Circle().fill(signal.color).frame(width:7,height:7)}
            if !dotOnly {Text(signal.title).foregroundColor(signal.color).font(.system(size:12))}
        }.fixedSize().accessibilityElement(children:.ignore).accessibilityLabel(signal.title)
    }
}

struct LocalModelSheet:View {
    @ObservedObject var model:App
    @Environment(\.dismiss) private var dismiss
    private var active:Bool {model.engine == .system}
    private var signal:SpeechSignal {model.speechSignal(.system)}
    private var checking:Bool {model.pendingCheck?.engine == .system}
    private var hint:String {
        if !model.speechOK {return tr("先允许语音识别，再检测普通话听写。","Allow Speech Recognition to test Mandarin.")}
        if checking {return tr("正在用本机生成的普通话短句测试识别…","Recognizing a Mandarin sample generated on this Mac…")}
        if let issue=model.localProblem {return issue.guidance}
        if signal.good {return tr("此 Mac 已成功识别普通话。","This Mac recognized Mandarin successfully.")}
        if let report=model.reports[.system],!report.ok {return report.text}
        return tr("请在「系统设置 → 键盘 → 听写」开启听写并添加普通话。","Enable Dictation and add Mandarin in System Settings → Keyboard.")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack(spacing:12){
                ModelIcon(provider:nil)
                Text(Engine.system.title).font(.system(size:20,weight:.semibold))
                if active {Text(tr("当前默认","Default")).font(.system(size:12)).foregroundColor(subdued)}
                Spacer()
                Button{dismiss()}label:{
                    Image(systemName:"xmark").frame(width:27,height:27).background(surface,in:Circle())
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel(tr("关闭","Close"))
            }
            Text(tr("由 Mac 识别普通话，无需 API Key，每次最长 55 秒。开启 AI 润色后，文字会另发给润色服务商。","Your Mac recognizes Mandarin without an API key, up to 55 seconds. AI Polish sends text to your chosen provider.")).caption()
            VStack(alignment:.leading,spacing:12){
                PermissionRows(model:model).speech
                Divider()
                HStack {
                    Label(tr("普通话听写","Mandarin Dictation"),systemImage:"waveform.circle")
                        .font(.system(size:14,weight:.medium))
                    Spacer()
                    if let issue=model.localProblem,!checking,model.speechOK {
                        Text(issue.tag).font(.system(size:11)).foregroundColor(subdued)
                    }
                    SignalLabel(signal:signal)
                }
                Text(hint).caption().fixedSize(horizontal:false,vertical:true)
                Button(action:model.openDictationSettings){
                    Label(tr("打开键盘设置","Open Keyboard settings"),systemImage:"arrow.up.right.square")
                        .font(.system(size:13,weight:.medium))
                }.buttonStyle(.plain).foregroundColor(lime)
            }.card(16)
            Text(tr("测试使用本机合成的短句，不开麦、不播放、不上传。","The test uses a synthesized phrase. No microphone, playback or uploads.")).caption()
            HStack(spacing:12){
                Button(tr("测试识别","Test recognition")){model.checkSpeech(.system)}
                    .buttonStyle(Pill(primary:true)).disabled(model.busy || checking || !model.speechOK)
                Spacer()
                Button(active ? tr("已设为默认","Default"):tr("设为默认","Set default")){
                    guard !model.busy else{return}
                    model.selectSpeech(.system)
                    if model.engine == .system {dismiss()}
                }.buttonStyle(Pill()).disabled(active || model.busy)
            }
        }.padding(22).frame(width:518).background(ink).foregroundColor(.white)
            .font(.system(size:13)).preferredColorScheme(.dark)
            .onAppear{
                model.localSheetVisible=true
                if model.speechOK && model.reports[.system]==nil {model.checkSpeech(.system)}
            }
            .onDisappear{
                model.localSheetVisible=false
                if !active && checking {model.cancelCheck()}
            }
    }
}
