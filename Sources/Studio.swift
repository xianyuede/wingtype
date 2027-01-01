import SwiftUI
import AppKit

struct BrandMark:View {
    static let mark=Bundle.main.url(forResource:"WingType-Mark",withExtension:"png").flatMap{NSImage(contentsOf:$0)}
    var body:some View {
        if let mark=Self.mark {
            Image(nsImage:mark).renderingMode(.original).resizable().scaledToFit().accessibilityHidden(true)
        }
    }
}
let lime=Color(red:199/255,green:242/255,blue:90/255)
let ink=Color(red:0.083,green:0.088,blue:0.098)
let subdued=Color(white:0.68)
let surface=Color(red:0.146,green:0.152,blue:0.169)
var titles:[String] {AppLanguage.current == .english ? ["Dictation","Input Settings","Vocabulary","Models","General","Permissions & Privacy"]:["听写","听写设置","个人词库","模型配置","通用设置","权限与隐私"]}
let icons=["waveform","slider.horizontal.3","character.book.closed","cpu","gearshape","lock.shield"]

extension View {
    // Section headings have extra space above, keeping them close to the content below.
    func sectionHeading()->some View {padding(.top,10)}

    func card(_ inset:CGFloat=20)->some View {
        padding(inset).frame(maxWidth:.infinity,alignment:.leading)
            .background(RoundedRectangle(cornerRadius:18,style:.continuous).fill(surface))
    }
    func caption()->some View {font(.system(size:13)).foregroundColor(subdued).lineSpacing(4)}
}
struct Pill:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var primary=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13,weight:.medium)).padding(.horizontal,15).frame(height:34)
            .foregroundColor(primary ? ink:.white)
            .background(primary ? lime:Color.white.opacity(0.087),in:Capsule())
            .opacity(!enabled ? 0.42 : configuration.isPressed ? 0.6:1)
    }
}

struct Signal:View {
    let level:Float
    let live:Bool
    var body:some View {
        Canvas { ctx,size in
            let n=45
            for i in 0..<n {
                let t=Double(i)/Double(n)
                let shape=abs(sin(t*12)*cos(t*5.4))*0.72+abs(sin(t*37))*0.27
                let height=4+size.height*shape*(live ? 0.14+0.86*Double(level):0.93)
                let rect=CGRect(x:Double(i)*size.width/Double(n),y:(size.height-height)/2,width:2.8,height:height)
                ctx.fill(Path(roundedRect:rect,cornerRadius:1.4),with:.color(lime.opacity(0.24+shape*0.76)))
            }
        }.animation(.linear(duration:0.08),value:level)
    }
}
struct Studio:View {
    @State private var showPrivacy=false
    @State private var showLocal=false
    @State private var snapshot:DiagnosticSnapshot?
    @ObservedObject var model:App
    private var m:App {model}
    private var recording:Bool {m.phase == .capturing}
    var body:some View {
        HStack(spacing:0) {
            sidebar.frame(width:205).background(ink)
            Divider().opacity(0.45)
            VStack(alignment:.leading,spacing:20) {
                HStack {
                    Text(titles[m.page]).font(.system(size:27,weight:.semibold))
                    Spacer()
                    Button{if m.engine == .system {showLocal=true} else {m.page=3}} label:{
                        HStack(spacing:7){
                            SignalLabel(signal:m.speechSignal(m.engine),dotOnly:true)
                            Text(m.engine.title).font(.system(size:12,weight:.medium))
                            Image(systemName:"chevron.down").font(.system(size:10))
                        }.foregroundColor(Color(white:0.84)).padding(.horizontal,12).frame(height:30)
                         .background(Color.white.opacity(0.055),in:Capsule())
                    }.buttonStyle(.plain)
                        .help(m.speechSignal(m.engine).title)
                        .accessibilityValue(m.speechSignal(m.engine).title)
                        .sheet(isPresented:$showLocal){LocalModelSheet(model:m)}
                }
                switch m.page {
                case 1:settings
                case 2:DictionaryPage(model:m)
                case 3:ModelCenter(model:m)
                case 4:GeneralSettings(model:m)
                case 5:privacy
                default:home
                }
                Spacer(minLength:0)
            }.padding(.horizontal,38).padding(.top,40).padding(.bottom,22)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(Color(red:0.105,green:0.111,blue:0.123)).ignoresSafeArea()
        .foregroundColor(Color(white:0.96)).accentColor(lime).preferredColorScheme(.dark)
        .onAppear {m.refreshKeys()}
        .onChange(of:m.page) { if $0==3 {m.refreshKeys()} }
    }
    private var sidebar:some View {
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:1) {
                BrandMark().frame(width:45,height:45)
                Text("WingType").font(.system(size:19,weight:.semibold))
            }.padding(.leading,4).padding(.top,46).padding(.bottom,18)
            ForEach(0..<titles.count,id:\.self){i in
                if i==1 {Text(tr("偏好设置","Preferences")).font(.system(size:11)).foregroundColor(.gray).padding(.leading,16).padding(.top,24).padding(.bottom,7)}
                Button{m.page=i} label:{
                    HStack(spacing:11){
                        Image(systemName:icons[i]).frame(width:20).foregroundColor(i==m.page ? lime:subdued)
                        Text(i==5 ? tr("权限与隐私","Privacy & Access"):titles[i]).font(.system(size:14,weight:.medium)).lineLimit(1).minimumScaleFactor(0.84).foregroundColor(i==m.page ? .white:subdued)
                        Spacer()
                        if i==5 && (!m.trusted || !m.isolated || !m.preferencesOK) {Circle().fill(.orange).frame(width:6,height:6)}
                    }.padding(.horizontal,14).frame(height:42)
                    .background(Color.white.opacity(i==m.page ? 0.08:0),in:RoundedRectangle(cornerRadius:12))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer(minLength:6)
            if let reminder=m.modelReminder {
                Button {m.page=3} label:{
                    VStack(alignment:.leading,spacing:6) {
                        HStack(spacing:6) {
                            Image(systemName:"key.fill")
                            Text(tr("配置 API Key","Set up API key")).fontWeight(.semibold)
                            Spacer()
                            Image(systemName:"arrow.right")
                        }.foregroundColor(lime).font(.system(size:13))
                        Text(reminder).font(.system(size:12)).lineSpacing(2).foregroundColor(Color(white:0.82))
                            .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                    }.padding(12).background(lime.opacity(0.075),in:RoundedRectangle(cornerRadius:12))
                }.buttonStyle(.plain).padding(.bottom,8)
            }
            Divider().opacity(0.5)
            #if WINGTYPE_UPDATES
            Button(action:m.checkUpdates) {
                HStack {
                    Text(App.displayName+"   "+m.version).font(.system(size:11,weight:.medium))
                    Spacer()
                    Image(systemName:m.updateReady ? "checkmark.circle.fill":"arrow.clockwise")
                        .foregroundColor(m.updateReady ? lime:subdued)
                }.padding(.horizontal,12).padding(.vertical,17).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundColor(subdued).disabled(!m.canRequestUpdate)
                .help(tr("检查更新…","Check for Updates…"))
                .accessibilityLabel(tr("检查更新","Check for Updates")).accessibilityValue(m.version)
            #else
            HStack{
                Text(App.displayName+"   "+m.version).font(.system(size:11,weight:.medium)).foregroundColor(.gray)
                Spacer()
            }.padding(.horizontal,12).padding(.vertical,17)
            #endif
        }.padding(.horizontal,14).padding(.bottom,5)
    }
    private var home:some View {
        VStack(alignment:.leading,spacing:14) {
            OutputMode(model:m)
            HStack(spacing:14) {
                VStack(alignment:.leading,spacing:7) {
                    Text(recording ? tr("正在听写…","Listening…") : (m.hold ? tr("按住 \(m.keyName) 说话","Hold \(m.keyName) to talk"):tr("按 \(m.keyName) 开始","Press \(m.keyName) to start")))
                        .font(.system(size:19,weight:.semibold))
                    Text((m.hold ? tr("松开结束","Release to finish"):tr("再按一次结束","Press again to stop"))+tr("  ·  Esc 取消  ·  ","  ·  Esc to cancel  ·  ")+(m.auto ? tr("自动上屏","Auto-insert"):tr("仅预览","Preview only"))).caption()
                    Text(m.status).font(.system(size:12)).foregroundColor(subdued).lineLimit(1).help(m.status)
                }
                Spacer(minLength:4)
                Signal(level:m.level,live:recording).frame(width:94,height:40).opacity(recording ? 1:0.55)
                Button{m.test()}label:{
                    Label(recording && m.manual ? tr("结束试录","Stop"):tr("试录一段","Try it"),systemImage:recording && m.manual ? "stop.fill":"mic.fill")
                }.buttonStyle(Pill()).disabled(m.busy && (!m.manual || !recording)).help(tr("试录只在这里预览","Preview without inserting"))
            }.padding(.horizontal,19).padding(.vertical,15).background(LinearGradient(colors:[Color(red:0.17,green:0.20,blue:0.17),surface],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:17,style:.continuous))
            if m.engine == .system && m.speechOK && !m.busy && m.speechSignal(.system).warning {
                HStack(spacing:12) {
                    Image(systemName:"exclamationmark.circle").foregroundColor(.yellow)
                    Text(m.localProblem?.guidance ?? (m.reports[.system]?.ok == false ? m.reports[.system]?.text:nil) ?? tr("请检查键盘设置中的听写与普通话资源。","Check Mandarin Dictation in Keyboard settings."))
                        .caption().fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:0)
                    if m.speechSignal(.system).needsKeyboard {
                        Button(tr("打开键盘设置","Keyboard settings"),action:m.openDictationSettings).buttonStyle(Pill()).fixedSize()
                    } else {
                        Button(tr("查看详情","Details")){showLocal=true}.buttonStyle(Pill()).fixedSize()
                    }
                }
            } else if !m.trusted || !m.preferencesOK {
                HStack {
                    Image(systemName:"exclamationmark.circle").foregroundColor(.orange)
                    Text(m.preferencesOK ? tr("全局快捷键未授权，仍可点「试录一段」后复制文字。","Shortcut unavailable. Try dictation here and copy the result."):(m.authorized ? tr("仅使用苹果本机听写时，需要允许系统语音识别。","Only Apple dictation needs Speech Recognition access."):tr("请先授权录音，再开始听写。","Allow recording to start dictation."))).caption()
                    Spacer()
                    Button(tr("前往授权","Permissions")){m.page=5}.buttonStyle(.plain).foregroundColor(lime)
                }
            } else if m.practiceHint && m.auto {
                HStack {
                    Image(systemName:"text.cursor").foregroundColor(lime)
                    Text(tr("打开备忘录，新建一条空白笔记，用上面的快捷键说一句话，看看文字是否出现在光标处。","Open a blank note in Notes. Use the shortcut above and check that your words appear at the cursor.")).caption()
                    Spacer()
                    Button(tr("知道了","Got it")){m.practiceHint=false}.buttonStyle(.plain).foregroundColor(lime)
                }
            }
            #if WINGTYPE_UPDATES
            if m.updateAvailable && m.updateMode == nil {
                UpdateConsent(model:m)
            }
            #endif
            HistoryList(model:m)
        }
    }
    private func row<V:View>(_ title:String,_ desc:String="",@ViewBuilder control:()->V)->some View {
        HStack(spacing:14) {
            VStack(alignment:.leading,spacing:5) {
                Text(title).font(.system(size:14,weight:.medium))
                if !desc.isEmpty {Text(desc).caption()}
            }
            Spacer()
            control()
        }.frame(minHeight:38)
    }
    private var settings:some View {
        VStack(alignment:.leading,spacing:14) {
            VStack(spacing:9) {
                HStack {
                    VStack(alignment:.leading,spacing:7) {
                        Label(tr("麦克风","Microphone"),systemImage:"mic").font(.system(size:15,weight:.semibold))
                        Text(tr("只改变 WingType 的输入设备","Only affects WingType.")).caption()
                    }
                    Spacer()
                    let system=tr("跟随系统默认","System default")
                    let device=m.devices.first{$0.id==m.input}
                    let title=m.input.isEmpty ? system:(device?.name ?? tr("设备已断开","Device disconnected"))
                    ChoiceMenu(title:tr("麦克风","Microphone"),value:title,symbol:"mic.fill") {
                        Button {m.input="";m.save()} label:{
                            if m.input.isEmpty {Label(system,systemImage:"checkmark")} else {Text(system)}
                        }
                        Divider()
                        ForEach(m.devices){d in
                            Button {m.input=d.id;m.save()} label:{
                                if m.input==d.id {Label(d.name,systemImage:"checkmark")} else {Text(d.name)}
                            }
                        }
                        if !m.input.isEmpty && device==nil {Text(title)}
                    }
                }
            }.card(18)
            ShortcutControls(model:m)
            VStack(spacing:9) {
                row(tr("自动上屏","Auto-insert"),tr("写入原输入框，不发送消息","Insert text without sending it.")) {
                    Toggle("",isOn:$model.auto).labelsHidden().toggleStyle(.switch).tint(lime).onChange(of:m.auto){_ in m.save()}
                }
                Divider()
                row(tr("自动补句号","Add a final period"),tr("只在整段结尾没有标点时添加句号","Only if the last sentence has no punctuation.")) {
                    Toggle("",isOn:$model.appendPeriod).labelsHidden().toggleStyle(.switch).tint(lime).onChange(of:m.appendPeriod){_ in m.save()}
                }
            }.card(16)
            if m.type4MeRunning {
                Label(tr("Type4Me 正在运行。若共用按键，请点击上方快捷键录入另一个键。","Type4Me is running. Use a different shortcut for each app."),systemImage:"exclamationmark.triangle")
                    .font(.system(size:12)).foregroundColor(.orange)
            } else {
                Text(tr("支持左右 Control、Option、Shift、Command、Fn 和 F1–F20。系统占用的按键可能无法录入。","Use either Control, Option, Shift, Command, Fn or F1–F20. Some keys are reserved.")).caption()
            }
        }.disabled(m.busy)
    }
    private var privacy:some View {
        ScrollView {
        VStack(alignment:.leading,spacing:14) {
            VStack(spacing:12){
                PermissionRows(model:m)
                if !m.trusted && m.accessRechecked {
                    VStack(alignment:.leading,spacing:7){
                        HStack {
                            Text(tr("开关已打开，仍然不可用？","Switch on but still unavailable?")).fontWeight(.medium)
                            Spacer()
                            Button(tr("定位当前应用 ↗","Show in Finder ↗")){m.revealCurrentApp()}.buttonStyle(.plain).foregroundColor(lime)
                        }
                        Text(tr("系统可能仍记着旧版本。请在辅助功能列表中用「−」移除旧版应用条目，点「+」添加下方的应用并开启。返回后会自动检测。","An older copy may have access. Remove its entry with “−”, then use “+” to add the app below and enable it. WingType checks again automatically.")).caption()
                        Text(Bundle.main.bundlePath).font(.system(size:11,design:.monospaced))
                            .foregroundColor(subdued).textSelection(.enabled).lineLimit(3)
                    }.font(.system(size:13)).padding(12).background(ink,in:RoundedRectangle(cornerRadius:10))
                } else if m.trusted && !m.isolated {
                    Text(tr("权限已生效。若按键仍被其他应用响应，请点「恢复监听」。不必重新授权。","Access is granted. If another app also responds, click Reconnect.")).caption()
                } else if m.accessRechecked {
                    Text(tr("已检测到授权和快捷键监听。可在备忘录试一次听写。","Access and shortcut listener are ready. Try dictating in Notes.")).caption()
                }
                if m.trusted {
                    HStack {
                        Text(tr("最近收到听写键","Last shortcut received")).foregroundColor(subdued)
                        Spacer()
                        if let date=m.lastShortcut {
                            Text(date.formatted(.dateTime.hour().minute().second())).monospacedDigit()
                        } else {Text(tr("本次启动尚未收到","None this session"))}
                    }.font(.system(size:12))
                    if m.type4MeRunning {
                        HStack {
                            Text(tr("Type4Me 正在运行。若按下后时间没变化，请分开设置快捷键。","Type4Me is running. If the time does not change, choose another key.")).caption()
                            Spacer()
                            Button(tr("修改快捷键","Change shortcut")){m.page=1}.buttonStyle(.plain).foregroundColor(lime)
                        }
                    }
                }
            }.card().disabled(m.busy)
            HStack(spacing:16) {
                VStack(alignment:.leading,spacing:7) {
                    Label(tr("用户隐私声明","Privacy statement"),systemImage:"hand.raised.fill")
                        .font(.system(size:15,weight:.semibold))
                    Text(tr("了解哪些数据留在本机，哪些会发送给模型服务商","See what stays on your Mac and what goes to providers.")).caption()
                }
                Spacer()
                Button(tr("查看","View")){showPrivacy=true}.buttonStyle(Pill())
            }.card(18).sheet(isPresented:$showPrivacy){PrivacyStatement()}
            VStack(alignment:.leading,spacing:14){
                HStack {
                    Label(tr("连接诊断","Connection checks"),systemImage:"stethoscope").font(.system(size:15,weight:.semibold))
                    Spacer()
                    Button(tr("预览诊断信息","Preview diagnostics")){snapshot=DiagnosticSnapshot(m)}.buttonStyle(Pill())
                }.sheet(item:$snapshot){item in
                    DiagnosticPanel(snapshot:item){m.copyText($0)}
                }
                if let error=m.reports[m.engine], !error.ok {
                    Text(error.text).caption().foregroundColor(.orange).textSelection(.enabled)
                }
                Button(tr("打开模型配置，测试连接与识别","Open Models to test connection and recognition")){m.page=3}.buttonStyle(.plain).foregroundColor(lime)
            }.card()
        }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}


struct PrivacyStatement:View {
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label(tr("用户隐私声明","Privacy statement"),systemImage:"hand.raised.fill")
                    .font(.system(size:20,weight:.semibold))
                Spacer()
                Button(tr("完成","Done")){dismiss()}.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
            }
            Text(tr("WingType 不会向开发者发送录音、听写内容、API Key 或使用统计。","WingType sends no recordings, transcripts, API keys or usage statistics to its developer."))
                .font(.system(size:14,weight:.medium)).lineSpacing(3)
            Divider()
            item("internaldrive",tr("保存在你的 Mac 上","On your Mac"),
                 tr("偏好和词库保存在本机，导出的词库是明文文件。API Key 存在系统钥匙串中。WingType 不保存录音文件。最近 \(RecentDictations.limit) 条听写仅在内存中保留，退出应用即清空。","Preferences and vocabulary stay on this Mac. Exports are plain text. Keys are stored in Keychain. WingType saves no audio files. The last \(RecentDictations.limit) dictations stay in memory until you quit."))
            item("cloud",tr("使用模型时发送的内容","What model providers receive"),
                 tr("本机听写在 Mac 上识别语音。云端识别会把音频和已启用的热词发给所选服务商。开启 AI 润色后，即使在本机听写，也会把本句文字发给润色服务商。云端数据由各服务商按其政策处理。","On-device speech runs on your Mac. Cloud speech sends audio and enabled vocabulary terms to your provider. AI Polish sends the transcript to its provider even for on-device speech. Each provider’s privacy policy applies."))
            item("doc.on.clipboard",tr("上屏和剪贴板","Text insertion and clipboard"),
                 tr("辅助功能用于全局快捷键和上屏。部分应用通过临时剪贴板接收文字，目标应用和剪贴板工具可能保留副本。","Accessibility enables shortcuts and insertion. Some apps receive text through the clipboard. The destination app and clipboard tools may keep copies."))
            item("arrow.down.circle",tr("软件更新","Software updates"),
                 tr("官网版从 wingtype.com 检查和下载更新。请求包含版本等基本信息，不含听写内容、词库或 API Key。可在「通用设置」改为仅手动检查。","The website build checks wingtype.com for updates and downloads them there. Requests include basic version information, never dictation, vocabulary or API keys. Choose manual checks in General."))
            item("chevron.left.forwardslash.chevron.right",tr("开源计划","Source code"),
                 tr("WingType 计划在 GitHub 开源。公开后，你可以查看源代码，核对数据处理方式。","WingType is planned for open source release on GitHub. Once published, you can review how it handles data."))
        }.padding(24).frame(width:540).background(ink).foregroundColor(.white).preferredColorScheme(.dark)
    }
    private func item(_ icon:String,_ title:String,_ body:String)->some View {
        HStack(alignment:.top,spacing:12) {
            Image(systemName:icon).foregroundColor(lime).frame(width:20)
            VStack(alignment:.leading,spacing:6) {
                Text(title).font(.system(size:14,weight:.semibold))
                Text(body).caption().fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
