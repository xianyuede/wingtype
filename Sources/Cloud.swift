import Foundation
import Security

struct Problem:LocalizedError {
    let message:String
    init(_ message:String){self.message=message}
    var errorDescription:String? {message}

    static func network(_ error:Error,http:Int?,close:Int,stage:String)->String {
        let n=(error as NSError).code
        let prefix="\(stage) · "
        if let http, http>=300 {
            switch http {
            case 400:return prefix+tr("HTTP 400，请核对接入参数、API Key 与资源版本","HTTP 400 · Check parameters, key and resource version")
            case 401:return prefix+tr("HTTP 401，密钥未通过鉴权，请核对 Key 和地域","HTTP 401 · Check API key and region")
            case 402:return prefix+tr("HTTP 402，请检查服务余额和计费状态","HTTP 402 · Check balance and billing status")
            case 403:return prefix+tr("HTTP 403，检查业务空间、模型权限或开通状态","HTTP 403 · Check workspace and model access")
            case 404:return prefix+tr("HTTP 404，检查接入地址和所选服务","HTTP 404 · Check service endpoint")
            case 429:return prefix+tr("HTTP 429，请检查额度、并发或稍后重试","HTTP 429 · Check quota or retry later")
            case 500...599:return prefix+tr("HTTP \(http)，服务端错误，请稍后再试","HTTP \(http) · Server error, try later")
            default:return prefix+tr("HTTP \(http)，请检查服务地址与可用性","HTTP \(http) · Check service endpoint")
            }
        }
        switch n {
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:return prefix+tr("DNS 解析失败，请检查 API Host 与网络","DNS error. Check host and network")
        case NSURLErrorNotConnectedToInternet:return prefix+tr("无网络连接","Offline")
        case NSURLErrorTimedOut:return prefix+tr("请求超时，请检查网络","Request timed out")
        case -1206 ... -1200:return prefix+tr("TLS 证书或安全连接错误（\(n)）","TLS error (\(n))")
        default:return prefix+tr("连接中断（\(close>0 ? "WS \(close) · ":"")错误 \(n)），检查网络与接入地址","Disconnected (\(close>0 ? "WS \(close) · ":"")\(n)). Check network and host.")
        }
    }
    static func rejected(_ code:String,_ message:String)->String{
        // Do not echo arbitrary strings from either field, even if they look like IDs.
        let known=["InvalidApiKey","PermissionDenied","QuotaExceeded","Throttling","TaskFailed","InvalidParameter"]
        let tag=known.contains(code) ? code:tr("服务错误","Service error")
        return tag+" · "+rejectionHint(code,message)
    }
    static func rejectionHint(_ code:String,_ message:String)->String {
        func hint(_ reason:String)->String? {
            func has(_ terms:String...)->Bool {terms.contains{reason.contains($0)}}
            if has("vocab","hotword","热词") {return tr("热词参数异常，关闭云端热词后重试","Disable cloud terms and retry")}
            if has("silence","no valid audio","无有效语音") {return tr("未识别到有效语音","No speech detected")}
            if has("payment","balance","arrear","余额","欠费") {return tr("请检查服务余额","Check your balance")}
            if has("thrott","limit","quota","额度","并发","限流") {return tr("检查额度或并发限制","Check quota and concurrency")}
            if has("permission","accessdenied","access denied","no access","forbidden","权限","未开通") {
                return tr("检查模型开通状态和空间权限","Check model and workspace access")
            }
            if has("invalidapi","invalid api key","invalidkey","key is invalid","密钥无效") {
                return tr("请检查密钥和所属地域","Check API key and region")
            }
            return nil
        }
        if code=="45000081" {return tr("未识别到有效语音","No speech detected")}
        // A specific error code wins. A mention of “API key” alone is ambiguous.
        let id=code.lowercased(),detail=message.lowercased()
        if let result=hint(id) ?? hint(detail) {return result}
        let reason=id+" "+detail
        if reason.contains("auth") || reason.contains("key") || reason.contains("密钥") {
            return tr("请检查密钥和所属地域","Check API key and region")
        }
        if reason.contains("model") || reason.contains("workspace") || reason.contains("access") {
            return tr("检查模型开通状态和空间权限","Check model and workspace access")
        }
        return tr("请核对接入地址、模型权限及请求参数","Check host, permissions and parameters")
    }
}

enum Wire {
    static let suffix=".cn-beijing.maas.aliyuncs.com"
    static let generic="dashscope.aliyuncs.com"
    static func normalize(_ value:String)->String? {
        var raw=value.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if raw.isEmpty {return ""}
        for scheme in ["https://","wss://"] where raw.hasPrefix(scheme) {raw.removeFirst(scheme.count);break}
        if raw.hasSuffix("/") {raw.removeLast()}
        if raw.hasSuffix(suffix){raw.removeLast(suffix.count)}
        guard raw.range(of:"^llm-[a-z0-9][a-z0-9-]{0,57}[a-z0-9]$",options:.regularExpression) != nil else{return nil}
        return raw
    }
    static func host(_ workspace:String)->URL? {
        guard let name=normalize(workspace) else{return nil}
        return URL(string:"wss://"+(name.isEmpty ? generic:name+suffix)+"/api-ws/v1/inference")
    }
    static func request(_ engine:Engine,workspace:String,key:String,id:String)throws->URLRequest {
        if engine == .doubao {
            var r=URLRequest(url:URL(string:"wss://openspeech.bytedance.com/api/v3/sauc/bigmodel_async")!)
            r.setValue(key,forHTTPHeaderField:"X-Api-Key")
            r.setValue(engine.rawValue,forHTTPHeaderField:"X-Api-Resource-Id")
            r.setValue(id,forHTTPHeaderField:"X-Api-Connect-Id")
            return r
        }
        guard engine.provider == .aliyun,let url=host(workspace) else{throw Problem(tr("请填写北京业务空间 ID 或完整 API Host","Enter the Beijing workspace ID or API host"))}
        var r=URLRequest(url:url)
        r.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        return r
    }
    static func pcm(_ samples:[Float])->Data {
        samples.map{Int16(max(-1,min(1,$0))*32767).littleEndian}.withUnsafeBytes{Data($0)}
    }
    static func command(id:String,finish:Bool,model:Engine,terms:[String]=[],polish:Bool=false)throws->String {
        var input=[String:Any]()
        var params:[String:Any]=["sample_rate":16000,"format":"pcm"]
        if !terms.isEmpty {
            if model == .aliyun {
                input["context"]=[["role":"user","content":[["type":"input_text","text":"领域词汇："+terms.joined(separator:"、")]]] as [String:Any]]
            } else {
                params["vocabulary"]=Dictionary(terms.map{($0,4)},uniquingKeysWith:max)
            }
        }
        if model == .message {
            params["disfluency_removal_enabled"]=polish
            params["intermediate_result_enabled"]=true
        }
        var payload:[String:Any]=["input":input]
        if !finish {
            payload["task_group"]="audio";payload["task"]="asr";payload["function"]="recognition"
            payload["model"]=model.rawValue;payload["parameters"]=params
        }
        let header=["task_id":id,"action":finish ? "finish-task":"run-task","streaming":"duplex"]
        return String(decoding:try JSONSerialization.data(withJSONObject:["header":header,"payload":payload]),as:UTF8.self)
    }
}

struct Sentences {
    var final=[Int:String]()
    var draft=""
    var text:String {final.keys.sorted().compactMap{final[$0]}.joined(separator:"\n")}
    mutating func accept(_ s:[String:Any]) {
        guard s["heartbeat"] as? Bool != true,let t=s["text"] as? String else{return}
        let id=s["sentence_id"] as? Int ?? (s["begin_time"] as? Int ?? final.count+1)
        if s["sentence_end"] as? Bool == true {final[id]=t;draft=""}
        else if final[id]==nil {draft=t}
    }
}

// Use uncompressed v1 frames. The server mirrors the compression selected by the client.
enum Volcano {
    static func packet(kind:UInt8,seq:Int32,body:Data)->Data {
        let flags:UInt8=seq<0 ? 3:1
        var bytes=Data([0x11,kind<<4 | flags,kind==1 ? 0x10:0x00,0])
        for n in [UInt32(bitPattern:seq),UInt32(body.count)] {withUnsafeBytes(of:n.bigEndian){bytes.append(contentsOf:$0)}}
        bytes.append(body)
        return bytes
    }
    static func start(id:String,terms:[String])throws->Data {
        var opts:[String:Any]=["model_name":"bigmodel","enable_itn":true,"enable_punc":true,"result_type":"full","show_utterances":true]
        if !terms.isEmpty {
            let context=try JSONSerialization.data(withJSONObject:["hotwords":terms.map{["word":$0]}])
            opts["corpus"]=["context":String(decoding:context,as:UTF8.self)]
        }
        let json:[String:Any]=["user":["uid":id],"audio":["format":"pcm","codec":"raw","rate":16000,"bits":16,"channel":1] as [String:Any],"request":opts]
        return packet(kind:1,seq:1,body:try JSONSerialization.data(withJSONObject:json))
    }
    static func decode(_ data:Data)throws->(text:String?,last:Bool) {
        let bad=Problem(tr("豆包响应帧格式异常","Invalid Doubao response"))
        let bytes=[UInt8](data)
        guard bytes.count>=8,bytes[0]>>4==1,bytes[2]&15==0 else{throw bad}
        var cursor=Int(bytes[0]&15)*4
        guard cursor>=4 else{throw bad}
        func read()throws->UInt32 {
            guard cursor+4<=bytes.count else{throw bad}
            defer{cursor+=4}
            return bytes[cursor..<(cursor+4)].reduce(0){$0<<8 | UInt32($1)}
        }
        let kind=bytes[1]>>4,flags=bytes[1]&15
        if flags&1 != 0 {_=try read()}
        if flags&4 != 0 {_=try read()}
        let code:UInt32? = kind==15 ? try read() : nil
        let size=Int(try read())
        guard cursor+size==bytes.count else{throw bad}
        let body=Data(bytes[cursor...])
        if let code {throw Problem(String(code)+" · "+Problem.rejectionHint(String(code),String(decoding:body,as:UTF8.self)))}
        guard kind==9,let obj=try JSONSerialization.jsonObject(with:body) as? [String:Any] else{throw bad}
        let result=obj["result"] as? [String:Any] ?? (obj["result"] as? [[String:Any]])?.first
        return (result?["text"] as? String, flags&2 != 0)
    }
}

private final class Transport:NSObject,URLSessionWebSocketDelegate,@unchecked Sendable {
    weak var owner:Cloud?
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
    func urlSession(_ session:URLSession,webSocketTask:URLSessionWebSocketTask,didOpenWithProtocol proto:String?) {owner?.opened()}
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){
        if let error {owner?.network(error)}
    }
}

// A dictation or probe owns one socket. Delegate and state transitions run on the main queue.
final class Cloud {
    let engine:Engine
    private let id=UUID().uuidString.replacingOccurrences(of:"-",with:"")
    private var pcm=Data()
    private let transport=Transport()
    private var session:URLSession?
    #if FIXTURE
    private var socket:ReplaySocket?
    func fixtureOpen(_ replay:ReplaySocket){
        precondition(!closed && socket == nil)
        socket=replay
        opened()
    }
    #else
    private var socket:URLSessionWebSocketTask?
    #endif
    private var ready=false,closed=false,sending=false,ending=false,sentFinish=false
    private var segments=Sentences()
    private var transcript=""
    private var sequence:Int32=1
    private let terms:[String],polish:Bool
    private var stage=tr("连接","Connect")
    var update:(String)->Void={_ in}
    var complete:(String)->Void={_ in}
    var failed:(String)->Void={_ in}
    var connected:()->Void={}
    var progress:(String)->Void={_ in}
    init(_ engine:Engine,terms:[String]=[],polish:Bool=false){
        self.engine=engine;self.terms=terms;self.polish=polish
        transport.owner=self
    }
    #if FIXTURE
    var fixtureStart:((String,Int,Bool)->Void)?
    #endif
    func start(workspace:String,key:String) {
        guard !closed, socket == nil else{return}
        #if FIXTURE
        guard let fixtureStart else {fail("Missing offline speech fixture");return}
        fixtureStart(key,pcm.count,ending)
        #else
        do {
            let req=try Wire.request(engine,workspace:workspace,key:key,id:id)
            let config=URLSessionConfiguration.ephemeral
            config.urlCache=nil;config.httpCookieStorage=nil;config.urlCredentialStorage=nil
            config.httpShouldSetCookies=false
            config.timeoutIntervalForRequest=60
            let client=URLSession(configuration:config,delegate:transport,delegateQueue:.main)
            session=client
            let ws=client.webSocketTask(with:req)
            socket=ws;stage=tr("握手","Handshake");progress(tr("正在连接 · 等待鉴权","Connecting · Authorizing"))
            ws.resume()
            DispatchQueue.main.asyncAfter(deadline:.now()+15){[weak self] in
                if let me=self,!me.ready {me.fail(me.stage+tr("超时，请检查网络或 API Host"," timed out. Check network or host"))}
            }
        }catch{fail(error.localizedDescription)}
        #endif
    }
    fileprivate func opened(){
        guard !closed,let socket else{return}
        stage=tr("任务启动","Start");progress(tr("已连接 · 等待模型响应","Connected · Waiting for model"))
        do {
            let first:URLSessionWebSocketTask.Message = engine == .doubao
                ? .data(try Volcano.start(id:id,terms:terms))
                : .string(try Wire.command(id:id,finish:false,model:engine,terms:terms,polish:polish))
            socket.send(first){[weak self] err in
                DispatchQueue.main.async {
                    guard let me=self,!me.closed else{return}
                    if let err {me.network(err);return}
                    // Some streaming servers wait for audio before returning any text.
                    if me.engine == .doubao {me.activate()}
                }
            }
            listen()
        }catch{fail(tr("启动参数编码失败","Could not encode request"))}
    }
    private func activate(){
        guard !closed,!ready else{return}
        ready=true;stage=tr("音频传输","Upload");connected();flush()
    }
    fileprivate func network(_ error:Error){
        guard !closed else{return}
        let response=socket?.response as? HTTPURLResponse
        let description=Problem.network(error,http:response?.statusCode,close:socket?.closeCode.rawValue ?? 0,stage:stage)
        if let code=response?.value(forHTTPHeaderField:"X-Api-Status-Code"),Int(code) != nil {
            fail(description+tr(" · 服务码 "," · Service code ")+code)
        } else {fail(description)}
    }
    private func fail(_ reason:String){
        guard !closed else{return}
        close();failed(reason)
    }
    private func listen(){
        socket?.receive{[weak self] result in
            DispatchQueue.main.async {
                guard let me=self,!me.closed else{return}
                switch result {
                case .failure(let error):me.network(error)
                case .success(let frame):
                    switch frame {
                    case .data(let data):me.parse(data)
                    case .string(let text):me.parse(Data(text.utf8))
                    @unknown default:me.fail(tr("未知响应","Unknown response"))
                    }
                    if !me.closed {me.listen()}
                }
            }
        }
    }
    private func parse(_ data:Data) {
        if engine == .doubao {
            do {
                let reply=try Volcano.decode(data)
                if let text=reply.text,!text.isEmpty {transcript=text;update(text)}
                if reply.last {
                    guard sentFinish else{fail(tr("豆包提前结束","Doubao ended early"));return}
                    close();complete(transcript)
                }
            } catch {fail(tr("豆包 · ","Doubao · ")+((error as? Problem)?.message ?? tr("响应解析失败","Invalid response")))}
            return
        }
        guard let obj=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let h=obj["header"] as? [String:Any] else{fail(tr("百炼响应格式异常","Invalid Alibaba Cloud response"));return}
        if h["event"] as? String == "task-failed" {
            fail(stage+" · "+Problem.rejected(h["error_code"] as? String ?? "TaskFailed",h["error_message"] as? String ?? ""));return
        }
        guard h["task_id"] as? String == id else{fail(tr("百炼任务 ID 不匹配","Task ID mismatch"));return}
        switch h["event"] as? String {
        case "task-started":activate()
        case "result-generated":
            if let p=obj["payload"] as? [String:Any],let o=p["output"] as? [String:Any],let s=o["sentence"] as? [String:Any] {
                segments.accept(s);update(segments.text+segments.draft)
            }
        case "task-finished":
            if sentFinish && segments.draft.isEmpty {close();complete(segments.text)}
            else{fail(tr("百炼提前结束或尾句未定稿","Alibaba Cloud ended early or omitted final text"))}
        default:break
        }
    }
    func append(_ samples:[Float]){enqueue(Wire.pcm(samples))}
    func enqueue(_ audio:Data){
        guard !closed && !ending else{return}
        guard pcm.count+audio.count<=32_000*20 else {fail(tr("网络发送积压超过 20 秒，已停止","Stopped after 20 s of backlog"));return}
        pcm.append(audio);flush()
    }
    private func flush(){
        guard let ws=socket,ready,!closed,!sending,!sentFinish else{return}
        let frame:URLSessionWebSocketTask.Message
        if engine == .doubao {
            // Keep at least one sample for the signed final packet.
            guard pcm.count>3200 || ending else{return}
            let count=min(3200,pcm.count),last=ending && count==pcm.count
            sequence+=1
            frame = .data(Volcano.packet(kind:2,seq:last ? -sequence:sequence,body:Data(pcm.prefix(count))))
            pcm.removeFirst(count);sentFinish=last
        } else if pcm.count>=3200 || (ending && !pcm.isEmpty) {
            let n=min(3200,pcm.count)
            frame = .data(Data(pcm.prefix(n)));pcm.removeFirst(n)
        } else if ending {
            sentFinish=true
            guard let command=try? Wire.command(id:id,finish:true,model:engine) else{fail(tr("结束参数编码失败","Could not encode final request"));return}
            frame = .string(command)
        } else {return}
        if sentFinish {stage=tr("等待定稿","Waiting for final text");progress(stage)}
        sending=true
        ws.send(frame){[weak self] err in
            DispatchQueue.main.async {
                guard let me=self,!me.closed else{return}
                if let err {me.network(err);return}
                me.sending=false;me.flush()
            }
        }
    }
    func end(){ending=true;flush()}
    func close(){
        guard !closed else{return}
        closed=true;socket?.cancel(with:.goingAway,reason:nil)
        session?.invalidateAndCancel();pcm=Data()
    }
}

// Handshake only. The probe never captures or streams audio.
final class Probe {
    let cloud:Cloud
    private let key:String
    private var finished=false
    private let begin=ProcessInfo.processInfo.systemUptime
    var progress:(String)->Void={_ in}
    var result:(Bool,String)->Void={_,_ in}
    init(engine:Engine,key:String){
        self.key=key
        cloud=Cloud(engine)
    }
    func run(workspace:String){
        cloud.progress={ [weak self] in self?.progress($0) }
        cloud.failed={ [weak self] in self?.finish(false,$0) }
        cloud.connected={ [weak self] in
            guard let s=self else{return}
            let elapsed=Int((ProcessInfo.processInfo.systemUptime-s.begin)*1000)
            let message=s.cloud.engine == .doubao ? tr("握手成功，本次未发送音频","Connected. No audio sent.") : tr("模型已就绪，本次未发送音频","Model ready. No audio sent.")
            s.finish(true,message+" · \(elapsed) ms")
        }
        cloud.start(workspace:workspace,key:key)
        DispatchQueue.main.asyncAfter(deadline:.now()+32){[weak self] in self?.finish(false,tr("测试超时，检查网络与服务状态","Test timed out. Check network and service."))}
    }
    func cancel(){finished=true;cloud.close();progress={_ in};result={_,_ in}}
    private func finish(_ ok:Bool,_ text:String){
        guard !finished else{return}
        let callback=result;cancel();callback(ok,text)
    }
}
