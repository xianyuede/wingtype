import SwiftUI
import AppKit

// A single control for the app's preference menus. The label truncates, while
// the menu items, help tag and accessibility value retain the complete name.
struct ChoiceMenu<Items:View>:View {
    let title:String
    let value:String
    let symbol:String
    var width:CGFloat=246
    @ViewBuilder var items:()->Items
    var body:some View {
        Menu(content:items) {
            HStack(spacing:9) {
                Image(systemName:symbol).frame(width:17)
                Text(value).font(.system(size:14,weight:.medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:4)
                Image(systemName:"chevron.down").font(.system(size:11,weight:.semibold))
            }.foregroundColor(Color(white:0.88)).padding(.horizontal,14)
                .frame(width:width,height:40).background(width<200 ? surface:ink,in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(title).accessibilityValue(value).help(value)
    }
}
struct LanguageMenu:View {
    @ObservedObject var model:App
    var compact=false
    var body:some View {
        ChoiceMenu(title:tr("界面语言","Interface language"),value:model.language.title,
                   symbol:"globe",width:compact ? 163:246) {
            ForEach(AppLanguage.allCases,id:\.self) { language in
                Button {model.setLanguage(language)} label:{
                    if model.language==language {Label(language.title,systemImage:"checkmark")}
                    else {Text(language.title)}
                }
            }
        }.disabled(model.busy)
    }
}
struct GeneralSettings:View {
    @ObservedObject var model:App
    var body:some View {
        VStack(spacing:14){
            HStack {
                VStack(alignment:.leading,spacing:7) {
                    Label(tr("界面语言","Interface language"),systemImage:"globe").font(.system(size:15,weight:.semibold))
                    Text(tr("立即生效，听写语言保持不变","Does not change speech recognition.")).caption()
                }
                Spacer()
                LanguageMenu(model:model)
            }.card(18)
            #if WINGTYPE_UPDATES
            UpdateSettings(model:model)
            #endif
            HStack {
                VStack(alignment:.leading,spacing:7) {
                    Label(tr("设置引导","Setup guide"),systemImage:"sparkles").font(.system(size:15,weight:.semibold))
                    Text(tr("回顾使用方法，查看权限状态","Review dictation and permissions.")).caption()
                }
                Spacer()
                Button(tr("重新查看","Show guide")){model.showGuide()}.buttonStyle(Pill()).disabled(model.busy)
            }.card(18)
        }
    }
}
struct PermissionRow:View {
    let icon:String
    let title:String
    let detail:String
    let allowed:Bool
    var checkLabel:String?=nil
    var check:()->Void={}
    var allowTitle:String?=nil
    let allow:()->Void
    var body:some View {
        HStack(spacing:13){
            Image(systemName:icon).font(.system(size:20,weight:.medium))
                .foregroundColor(allowed ? accessGreen:subdued).frame(width:42,height:42)
                .background(Color.white.opacity(0.05),in:RoundedRectangle(cornerRadius:11))
            VStack(alignment:.leading,spacing:5){
                Text(title).font(.system(size:15,weight:.semibold))
                Text(detail).caption().fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:4)
            if let checkLabel {
                Button(checkLabel,action:check).font(.system(size:12)).foregroundColor(subdued).buttonStyle(.plain)
            }
            if allowed {
                HStack(spacing:7) {
                    Circle().fill(accessGreen).frame(width:7,height:7)
                    Text(tr("已允许","Allowed")).font(.system(size:13,weight:.medium))
                }.foregroundColor(accessGreen).fixedSize().accessibilityElement(children:.combine)
            } else {
                Button(allowTitle ?? tr("允许","Allow"),action:allow).buttonStyle(Pill(primary:true))
            }
        }.frame(minHeight:54)
    }
}
private let accessGreen=Color(red:0.40,green:0.84,blue:0.52)
struct PermissionRows:View {
    @ObservedObject var model:App
    private var settings:String {tr("打开设置","Settings")}
    var microphone:some View {
        PermissionRow(icon:"mic",title:tr("麦克风","Microphone"),
            detail:model.micDenied ? tr("请在系统设置中打开 WingType 的麦克风权限","Enable WingType in Microphone settings."):
                tr("仅在听写和试录时采集声音","Records only during dictation and mic tests."),
            allowed:model.authorized,allowTitle:model.micDenied ? settings:nil,allow:model.requestMicrophone)
    }
    var speech:some View {
        PermissionRow(icon:"waveform",title:tr("系统语音识别","Speech Recognition"),
            detail:model.speechDenied ? tr("请在系统设置中允许 WingType 识别语音","Enable WingType in Speech Recognition settings."):
                (model.speechOK ? tr("允许 WingType 使用本机语音识别","WingType can use on-device recognition."):
                tr("本机识别还需在「系统设置 → 键盘」开启听写","Also enable Dictation in System Settings → Keyboard.")),
            allowed:model.speechOK,allowTitle:model.speechDenied ? settings:nil,allow:model.requestSpeech)
    }
    var accessibility:some View {
        PermissionRow(icon:"accessibility",title:tr("辅助功能","Accessibility"),
            detail:tr("使用全局快捷键，将文字写入当前输入框","Enables global shortcuts and text insertion."),
            allowed:model.trusted,checkLabel:model.guideStep != nil ? nil :
                (model.trusted && !model.isolated ? tr("恢复监听","Reconnect"):tr("重新检测","Recheck")),
            check:model.recheckAccess,allow:model.assist)
    }
    var body:some View {
        microphone
        if model.engine == .system {Divider();speech}
        Divider()
        accessibility
    }
}

struct AppShell:View {
    @ObservedObject var model:App
    var body:some View {
        Group {
            if model.guideStep != nil {SetupGuide(model:model)}
            else {
                ZStack {
                    Studio(model:model)
                        .allowsHitTesting(model.readingID==nil)
                        .accessibilityHidden(model.readingID != nil)
                    if let id=model.readingID,let row=model.history.first(where:{$0.id==id}) {
                        DictationReader(item:row,copy:model.copy){model.readingID=nil}
                            .id(id)
                    }
                }
            }
        }.id(model.language).environment(\.locale,Locale(identifier:model.language.rawValue))
    }
}
private struct SetupGuide:View {
    @ObservedObject var model:App
    private var step:Int {model.guideStep ?? 0}
    @State private var key=""
    @State private var error=""
    @State private var tutorial=false
    private var steps:[String] {[tr("欢迎","Welcome"),tr("系统权限","Permissions"),tr("模型配置","Models")]}
    private var permissions:PermissionRows {PermissionRows(model:model)}
    private var keyState:Vault.State {model.keys[.aliyun] ?? .checking}
    private func finish(){
        key=""
        model.finishGuide()
        model.practiceHint=model.engine.cloud && model.authorized && model.trusted && model.auto
    }
    private func save(){
        if keyState.usable {model.useRecommendedModels();finish();return}
        model.saveGuideKey(key){message in
            if let message {error=message}
            else {finish()}
        }
    }
    var body:some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:7){
                HStack(spacing:1){BrandMark().frame(width:42,height:42);Text("WingType").font(.system(size:19,weight:.bold))}
                    .padding(.leading,12).padding(.top,58)
                Text(tr("设置引导","Setup")).font(.system(size:12,weight:.medium)).foregroundColor(subdued)
                    .padding(.leading,12).padding(.top,36).padding(.bottom,7)
                ForEach(0..<3,id:\.self){ i in
                    HStack(spacing:12){
                        ZStack {
                            Circle().fill(i==step ? lime:Color.white.opacity(0.07))
                            if i<step {Image(systemName:"checkmark").foregroundColor(lime)}
                            else {Text("\(i+1)").foregroundColor(i==step ? ink:subdued)}
                        }.font(.system(size:12,weight:.bold)).frame(width:24,height:24)
                        Text(steps[i])
                            .font(.system(size:14,weight:.medium)).foregroundColor(i==step ? .white:subdued)
                        Spacer()
                    }.padding(.horizontal,12).frame(height:44)
                        .background(Color.white.opacity(i==step ? 0.08:0),in:RoundedRectangle(cornerRadius:11))
                }
                Spacer()
                LanguageMenu(model:model,compact:true).disabled(model.savingGuide).padding(.bottom,24).frame(maxWidth:.infinity)
            }.padding(.horizontal,14).frame(width:205).background(ink)
            Divider()
            VStack(alignment:.leading,spacing:16) {
                if tutorial {
                    BailianTutorial()
                } else {
                    switch step {
                    case 0: welcome
                    case 1: access
                    default: configuration
                    }
                }
                Spacer(minLength:0)
                Divider()
                HStack(spacing:12) {
                    if tutorial {
                        Button(tr("返回配置","Back to setup")){tutorial=false}.buttonStyle(Pill(primary:true))
                        Spacer()
                    } else {
                        if step>0 {
                            Button(tr("上一步","Back")){
                                key="";error="";model.moveGuide(to:step-1)
                            }.buttonStyle(Pill())
                        }
                        Spacer()
                        switch step {
                        case 0:
                            Button(tr("开始设置","Get started")){model.moveGuide(to:1)}.buttonStyle(Pill(primary:true))
                        case 1:
                            Button(tr("下一步","Continue")){model.moveGuide(to:2)}.buttonStyle(Pill(primary:true))
                        default:
                            let ready=keyState.usable && model.usingRecommended
                            if !ready {
                                Button(tr("跳过，进入应用","Skip for now"),action:finish).buttonStyle(Pill())
                            }
                            if keyState == .blocked {
                                Button(tr("去模型配置","Open Models")){model.models()}.buttonStyle(Pill(primary:true))
                            } else {
                                Button(saveTitle,action:save).buttonStyle(Pill(primary:true))
                                    .disabled(!keyState.usable && (keyState != .missing || key.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
                            }
                        }
                    }
                }.disabled(model.savingGuide)
            }.padding(.horizontal,40).padding(.top,50).padding(.bottom,26)
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(Color(red:0.105,green:0.111,blue:0.123)).ignoresSafeArea()
            .foregroundColor(.white).accentColor(lime)
    }
    private func heading(_ title:String,_ subtitle:String)->some View {
        VStack(alignment:.leading,spacing:12){
            Text(title).font(.system(size:28,weight:.bold))
            Text(subtitle).font(.system(size:14)).foregroundColor(subdued).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func feature(_ symbol:String,_ title:String,_ detail:String)->some View{
        HStack(spacing:17) {
            Image(systemName:symbol).font(.system(size:19,weight:.medium)).foregroundColor(lime)
                .frame(width:43,height:43).background(lime.opacity(0.085),in:RoundedRectangle(cornerRadius:12))
            VStack(alignment:.leading,spacing:5) {
                Text(title).font(.system(size:15,weight:.semibold))
                Text(detail).caption().fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    private var welcome:some View {
        VStack(alignment:.leading,spacing:22) {
            heading(tr("欢迎使用 \(App.displayName)","Welcome to \(App.displayName)"),
                    tr("在聊天、写作或编程时，说出想法，文字就会出现在光标处。","Speak your thoughts in a chat, document or code editor. Text appears at your cursor."))
            VStack(alignment:.leading,spacing:15) {
                feature("keyboard",tr("快捷键听写","Dictate with a shortcut"),
                    model.hold ? tr("按住 \(model.keyName) 说话，松开结束。不会自动发送消息。","Hold \(model.keyName) to talk, release to finish. Messages never auto-send."):
                        tr("按一下 \(model.keyName) 开始，再按一下结束。不会自动发送消息。","Press \(model.keyName) to start and again to stop. Messages never auto-send."))
                Divider()
                feature("wand.and.stars",tr("AI 轻润色","Light AI polish"),
                    tr("清理口头词、重复和多余的断句，保留你的表达习惯。","Clean up fillers, repetition and awkward breaks while keeping your voice."))
                Divider()
                feature("character.book.closed",tr("个人词库","Personal vocabulary"),
                    tr("记住人名、产品名和专业术语，减少反复纠错。","Save names, products and technical terms to avoid repeat corrections."))
            }.card(18)
            if model.installHint {
                Label(tr("请先退出，把 WingType 拖入「应用程序」，再从那里打开并授权。","Quit and drag WingType into Applications. Reopen it there before granting access."),systemImage:"externaldrive").caption()
            } else {
                Label(tr("推荐使用阿里云百炼的千问 3.1 Streaming 听写，搭配 Qwen Flash 润色。","We recommend Qwen 3.1 Streaming for speech and Qwen Flash for polish via Alibaba Cloud."),systemImage:"sparkles").caption()
            }
        }
    }
    @ViewBuilder private var access:some View {
        heading(tr("开启听写权限","Allow dictation access"),
                tr("点击「允许」逐项授权。你也可以先继续，稍后在「权限与隐私」中设置。","Allow each permission below, or continue and grant access later in Permissions & Privacy."))
        VStack(spacing:16){
            permissions.microphone
            Divider()
            permissions.accessibility
        }.card(20)
        if model.trusted && model.authorized {
            Label(tr("权限已就绪，可以继续配置模型。","Permissions are ready. Continue to model setup."),systemImage:"checkmark.circle.fill").foregroundColor(lime)
        } else if !model.trusted {
            Text(tr("打开系统设置后，在「辅助功能」中开启 \(App.displayName)。如果列表里没有它，可拖入提示卡上的应用。返回后会自动检测。","Turn on \(App.displayName) in Accessibility. If it is missing, drag the app from the floating card into the list. Access is checked on return.")).caption()
        }
    }
    private var saveTitle:String {
        if model.savingGuide {return tr("正在保存…","Saving…")}
        if keyState.usable {
            return model.usingRecommended ? tr("进入应用","Open app"):tr("使用推荐模型","Use recommended models")
        }
        if !model.needsSpeechDefault || model.textModel != nil {return tr("保存并进入应用","Save and continue")}
        return tr("保存并使用推荐模型","Save and use recommended models")
    }
    @ViewBuilder private var configuration:some View {
        heading(tr("配置阿里云百炼","Set up Alibaba Cloud"),
                tr("一个 API Key 就能配置语音识别和 AI 润色。","Use a single Bailian API key for speech recognition and AI Polish."))
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Label(tr("语音识别","Speech"),systemImage:"waveform").foregroundColor(subdued)
                Spacer()
                Text(keyState.usable || model.needsSpeechDefault ? Engine.streaming.title:model.engine.title).fontWeight(.semibold)
            }
            HStack {
                Label(tr("AI 润色","AI Polish"),systemImage:"wand.and.stars").foregroundColor(subdued)
                Spacer()
                Text(keyState.usable ? TextModel.qwen.title:(model.textModel ?? .qwen).title).fontWeight(.semibold)
            }
            Divider()
            HStack {
                Text(tr("北京地域 API Key","Beijing API key")).fontWeight(.medium)
                Spacer()
                Button(tr("如何获取 API Key？","How do I get a key?")){tutorial=true}
                    .buttonStyle(.plain).foregroundColor(lime)
            }
            if keyState == .missing {
                HStack(spacing:8) {
                    Link(tr("百炼首页 ↗","Bailian home ↗"),destination:BailianTutorial.home)
                    Text(tr("登录后前往","Sign in, then open")).foregroundColor(subdued)
                    Link(tr("API Key 管理页 ↗","API Keys ↗"),destination:BailianTutorial.keys)
                    Text(tr("创建并复制密钥","to create and copy a key.")).foregroundColor(subdued)
                }.font(.system(size:13)).foregroundColor(lime)
                SecureField(tr("粘贴百炼 API Key","Paste your Bailian API key"),text:$key)
                    .textFieldStyle(.plain).padding(12).background(ink,in:RoundedRectangle(cornerRadius:9))
                    .onChange(of:key){_ in error=""}
            } else if keyState == .blocked {
                Text(tr("暂时无法读取钥匙串。请前往模型配置重试，原密钥会保留。","Keychain unavailable. Retry in Models. Your existing key is preserved.")).foregroundColor(.orange)
            } else {
                Label(keyState.usable ? tr("沿用已保存的密钥，无需再次输入","Using your saved key. No need to re-enter it."):keyState.description,
                      systemImage:keyState.usable ? "checkmark.circle":"clock").foregroundColor(keyState.usable ? lime:subdued)
            }
            if !error.isEmpty {Text(error).foregroundColor(.orange).font(.system(size:12))}
        }.font(.system(size:14)).card(18).disabled(model.savingGuide)
        let sent=model.cloudTerms ? tr("音频和词库标准词","audio and vocabulary terms"):tr("音频","audio")
        Text(tr("密钥保存在本机钥匙串。推荐模型会将听写\(sent)发给百炼，仅开启 AI 润色后另发文字。服务可能计费。","Your key stays in Keychain. Recommended models send \(sent) to Alibaba Cloud. AI Polish sends text only when enabled. Fees may apply.")).caption()
        if !keyState.usable {
            Text(tr("暂不配置？跳过后可在「模型配置」使用苹果系统中文听写。","No key? Skip this step and use Apple Speech in Models.")).caption()
        }
    }
}

struct BailianTutorial:View {
    static let home=URL(string:Provider.aliyun.guide)!
    static let keys=URL(string:"https://bailian.console.aliyun.com/cn-beijing/model/settings/api-key")!
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            Text(tr("获取百炼 API Key","Get a Bailian API key")).font(.system(size:22,weight:.semibold))
            instruction(1,tr("打开阿里云百炼首页","Open Alibaba Cloud Bailian"),url:Self.home)
            instruction(2,tr("登录或注册阿里云账号。首次使用按提示开通百炼。","Sign in or register. Activate Bailian if prompted."))
            instruction(3,tr("进入 API Key 管理页 · 华北 2（北京）","Open API Keys · Beijing"),
                        url:Self.keys)
            instruction(4,tr("点击「创建 API Key」，个人使用可选默认业务空间。确认后立即复制完整密钥，关闭弹窗后可能无法再查看。","Click Create API Key. For personal use, choose the default workspace. Copy the full key before closing the dialog."))
            instruction(5,tr("返回 WingType，把密钥粘贴到 API Key 输入框并保存。","Return to WingType, paste the key into the API key field and save."))
            Divider()
            Text(tr("请勿将密钥发给他人或放进截图。语音识别和润色可能产生费用。","Keep the key out of messages and screenshots. Speech and polish may incur charges.")).caption()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func instruction(_ number:Int,_ text:String,url:URL?=nil)->some View {
        HStack(alignment:.top,spacing:12) {
            Text(String(number)).font(.system(size:12,weight:.semibold)).foregroundColor(lime)
                .frame(width:23,height:23).background(lime.opacity(0.1),in:Circle())
            Group {
                if let link=url {
                    Link(text+" ↗",destination:link).foregroundColor(lime)
                } else {Text(text)}
            }.font(.system(size:14)).lineSpacing(4).fixedSize(horizontal:false,vertical:true).padding(.top,2)
        }
    }
}
