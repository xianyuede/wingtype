import SwiftUI

// Keep service messages, user input and device identifiers out of the snapshot.
enum CheckResult:Equatable {
    case success, connected, timeout, failed, http(Int)
    static func failure(_ message:String)->Self {
        if let range=message.range(of:#"\bHTTP [45][0-9]{2}\b"#,options:.regularExpression),
           let code=Int(message[range].suffix(3)) {return .http(code)}
        if message.contains("超时") || message.localizedCaseInsensitiveContains("timed out") {return .timeout}
        return .failed
    }
    var label:String {
        switch self {
        case .success:return tr("成功","OK")
        case .connected:return tr("仅连接成功","Connected only")
        case .timeout:return tr("超时","Timeout")
        case .failed:return tr("失败","Failed")
        case .http(let code):return "HTTP \(code)"
        }
    }
}

struct DiagnosticSnapshot:Identifiable {
    let id=UUID()
    let text:String
    init(_ app:App){
        let os=ProcessInfo.processInfo.operatingSystemVersion
        #if arch(arm64)
        let arch="arm64"
        #elseif arch(x86_64)
        let arch="x86_64"
        #else
        let arch="—"
        #endif
        func permission(_ allowed:Bool)->String {allowed ? tr("已允许","Allowed"):tr("未授权","Not granted")}
        func status(_ report:App.Report?)->String {
            guard let report else{return tr("暂无结果","No result")}
            return (report.ok ? (report.tested ? CheckResult.success:.connected):.failure(report.text)).label
        }
        let build = (Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String)
            .flatMap(Int.init).map { " (\($0))" } ?? ""
        var lines=[
            "WingType \(app.version)\(build) · macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) · \(arch)",
            tr("麦克风","Microphone")+" · "+permission(app.authorized),
            tr("辅助功能","Accessibility")+" · "+permission(app.trusted),
            tr("快捷键独占监听","Exclusive shortcut listener")+" · "+(app.isolated ? tr("已启用","On"):tr("未启用","Off")),
            tr("语音识别","Speech")+" · "+app.engine.title
        ]
        if app.engine.cloud {
            lines.append(tr("语音连接或识别","Speech connection or recognition")+" · "+status(app.reports[app.engine]))
        } else {
            lines.append(tr("系统语音权限","Speech permission")+" · "+permission(app.speechOK))
            if let issue=app.localProblem {
                lines.append(tr("本机识别错误","Local speech error")+" · "+issue.tag)
            }
        }
        if app.polishing,let model=app.textModel {
            lines.append(tr("AI 润色","AI Polish")+" · "+model.title)
            lines.append(tr("最近润色","Last polish")+" · "+(app.polishResults[model]?.label ?? tr("暂无结果","No result")))
            if let test=app.textReports[model] {lines.append(tr("润色模型测试","Polish test")+" · "+status(test))}
        } else {
            lines.append(tr("AI 润色 · 关闭","AI Polish · Off"))
        }
        text=lines.joined(separator:"\n")
    }
}

struct DiagnosticPanel:View {
    let snapshot:DiagnosticSnapshot
    let copy:(String)->Bool
    @Environment(\.dismiss) private var dismiss
    @State private var failure=false
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Label(tr("诊断信息预览","Diagnostic preview"),systemImage:"stethoscope").font(.system(size:20,weight:.semibold))
            Text(tr("仅复制下方内容，不会自动发送。密钥、听写内容、词库和个人路径均已排除。","Only the details below will be copied. Nothing is sent. Keys, dictation, vocabulary and personal paths are excluded.")).caption()
            Text(verbatim:snapshot.text).textSelection(.enabled).font(.system(size:13,design:.monospaced))
                .lineSpacing(7).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                .padding(16).background(ink,in:RoundedRectangle(cornerRadius:12))
            if failure {Text(tr("复制失败，请选中文字手动复制。","Select and copy the text manually.")).foregroundColor(.orange)}
            HStack {
                Spacer()
                Button(tr("取消","Cancel")){dismiss()}.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
                Button{if copy(snapshot.text){dismiss()}else{failure=true}} label:{
                    Label(tr("复制诊断信息","Copy diagnostics"),systemImage:"doc.on.doc")
                }.buttonStyle(Pill(primary:true))
            }
        }.padding(24).frame(width:500).background(surface).foregroundColor(.white).preferredColorScheme(.dark)
    }
}
