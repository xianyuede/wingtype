import Foundation

// The fixture build replaces the WebSocket. Cloud still builds the start,
// audio and finish messages and processes replies on its usual main queue.
final class ReplaySocket {
    typealias Message=URLSessionWebSocketTask.Message
    let response:URLResponse?=nil
    let closeCode=URLSessionWebSocketTask.CloseCode.goingAway
    private(set) var sent=[Message]()
    var replies=[Result<Message,Error>]()
    var onStart:()->Void={}
    var onClose:()->Void={}
    func send(_ message:Message,completionHandler:(Error?)->Void){
        sent.append(message)
        if sent.count==1 {onStart();onStart={}}
        completionHandler(nil)
    }
    func receive(completionHandler:(Result<Message,Error>)->Void){
        precondition(!replies.isEmpty,"Stream did not terminate")
        completionHandler(replies.removeFirst())
    }
    func cancel(with code:URLSessionWebSocketTask.CloseCode,reason:Data?){
        let finished=onClose
        onClose={}
        DispatchQueue.main.async {finished()}
    }
}

private enum Scenario:CaseIterable {
    case final, moved, offline, interrupted, invalid, cancelled, permission, quota
}

private func object(_ data:Data)->[String:Any] {
    try! JSONSerialization.jsonObject(with:data) as! [String:Any]
}

private func script(_ socket:ReplaySocket,_ model:Engine,_ scenario:Scenario){
    typealias Reply=Result<ReplaySocket.Message,Error>
    let offline=Reply.failure(URLError(.notConnectedToInternet))
    let partial="请检查"
    let text="请检查扣得克斯"
    let terms=scenario == .final ? ["Codex","SwiftUI"]:[]
    let start=socket.sent[0]
    if model == .doubao {
        guard case .data(let frame)=start else{fatalError("Expected binary start")}
        let request=object(frame.dropFirst(12))["request"] as! [String:Any]
        if terms.isEmpty {precondition(request["corpus"]==nil)}
        else {
            let context=(request["corpus"] as! [String:String])["context"]!
            let words=object(Data(context.utf8))["hotwords"] as! [[String:String]]
            precondition(words.compactMap{$0["word"]}==terms)
        }
        func reply(_ value:String,last:Bool)->Reply{
            // Server frames carry a JSON body and a signed sequence number.
            let body=Data(#"{"result":{"text":"\#(value)"}}"#.utf8)
            let seq:[UInt8]=last ? [255,255,255,254]:[0,0,0,1]
            let header=Data([0x11,last ? 0x93:0x91,0x10,0]+seq+[0,0,0,UInt8(body.count)])
            return .success(.data(header+body))
        }
        socket.replies=[reply(partial,last:false),reply(text,last:true)]
    } else {
        guard case .string(let command)=start else{fatalError("Expected JSON start")}
        let task=object(Data(command.utf8))
        let id=(task["header"] as! [String:String])["task_id"]!
        let payload=task["payload"] as! [String:Any]
        let params=payload["parameters"] as! [String:Any]
        let input=payload["input"] as! [String:Any]
        precondition(payload["model"] as? String == model.rawValue)
        if model == .aliyun && !terms.isEmpty {
            let context=input["context"] as! [[String:Any]]
            let content=context[0]["content"] as! [[String:String]]
            precondition(content[0]["text"]=="领域词汇："+terms.joined(separator:"、"))
        } else if !terms.isEmpty {
            precondition(params["vocabulary"] as? [String:Int] == ["Codex":4,"SwiftUI":4])
        } else {precondition(input.isEmpty && params["vocabulary"]==nil)}
        func reply(_ event:String,_ value:String="",final:Bool=false)->Reply {
            let sentence:[String:Any]=["sentence_id":1,"text":value,"sentence_end":final]
            let frame:[String:Any]=["header":["task_id":id,"event":event],
                                    "payload":["output":["sentence":sentence]]]
            let data=try! JSONSerialization.data(withJSONObject:frame)
            return .success(.string(String(decoding:data,as:UTF8.self)))
        }
        let done=reply("result-generated",text,final:true)
        socket.replies=[reply("task-started"),reply("result-generated",partial),done,done,reply("task-finished")]
    }
    switch scenario {
    case .offline:socket.replies=[offline]
    case .interrupted:socket.replies=Array(socket.replies.prefix(model == .doubao ? 1:2))+[offline]
    case .invalid:socket.replies=[.success(.data(Data([0])))]
    case .permission,.quota:
        let detail=scenario == .permission ? "API key has no access to model":"API key quota exceeded"
        let message=detail+" fixture-private"
        if model == .doubao {
            let body=Data(message.utf8)
            // Synthetic numeric service code, followed by the message length.
            socket.replies=[.success(.data(Data([0x11,0xf0,0,0,0,0,0,7,0,0,0,UInt8(body.count)])+body))]
        } else {
            let header=["event":"task-failed","error_code":"fixture-account","error_message":message]
            let data=try! JSONSerialization.data(withJSONObject:["header":header])
            socket.replies=[.success(.string(String(decoding:data,as:UTF8.self)))]
        }
    default:break
    }
}

private func checkAudio(_ frames:[ReplaySocket.Message],_ model:Engine){
    let binary=frames.dropFirst().compactMap {frame -> Data? in
        if case .data(let data)=frame{return data}
        return nil
    }
    let expected=Wire.pcm([Float](repeating:0.02,count:1601))
    if model == .doubao {
        precondition(frames.count==3 && binary.count==2)
        precondition(binary[0][1]==0x21 && binary[1][1]==0x23)
        precondition(binary[0].dropFirst(12)+binary[1].dropFirst(12)==expected)
    } else {
        precondition(frames.count==4 && binary.count==2 && binary[0]+binary[1]==expected)
        guard case .string(let command)=frames.last! else{fatalError("Missing finish")}
        let header=object(Data(command.utf8))["header"] as! [String:String]
        precondition(header["action"]=="finish-task")
    }
}

func runSpeechReplays(){
    let cases=Engine.allCases.filter(\.cloud).flatMap{model in Scenario.allCases.map{(model,$0)}}
    func run(_ index:Int){
        if index==cases.count {
            print("PASS",index,"offline speech replays")
            exit(0)
        }
        let (model,scenario)=cases[index]
        let store=SlowStore(),socket=ReplaySocket()
        let c=Controller(store:store)
        var rows=[Dictation](),writes=[String](),errors=[String]()
        var cards=[String]()
        c.showRecovery={text,incomplete in
            precondition(incomplete == (scenario == .interrupted))
            cards.append(text)
        }
        c.engine=model
        c.vocabulary=Vocabulary("扣得克斯 => Codex\nSwiftUI\nsk-example\nhttps://example.org")
        c.cloudTerms=scenario == .final
        c.history={rows=$0}
        c.diagnostic={engine,ok,message in
            precondition(engine==model)
            if !ok {errors.append(message)}
        }
        socket.onStart={script(socket,model,scenario)}
        socket.onClose={
            precondition(c.session.phase == .idle && store.reads==0)
            precondition(rows.allSatisfy{$0.engine==model})
            switch scenario {
            case .final,.moved:
                checkAudio(socket.sent,model)
                precondition(errors.isEmpty && rows.count==1 && rows[0].text=="请检查Codex。")
                precondition(rows[0].delivery==(scenario == .final ? "inserted":"Focus changed"))
            case .offline,.interrupted:
                precondition(errors.count==1 && errors[0].contains(tr("无网络连接","Offline")))
                if scenario == .offline {precondition(rows.isEmpty)}
                else {precondition(rows.count==1 && rows[0].needsReview && rows[0].text=="请检查")}
            case .invalid:precondition(errors.count==1 && rows.isEmpty)
            case .permission,.quota:
                precondition(errors.count==1 && rows.isEmpty && !errors[0].contains("fixture-"))
                precondition(errors[0].contains(scenario == .permission ? tr("权限","access"):tr("额度","quota")))
            case .cancelled:precondition(errors.isEmpty && rows.isEmpty)
            }
            c.fixtureDuplicate("迟到的结果")
            precondition(writes==(scenario == .final ? ["请检查Codex。"]:[]))
            precondition(cards == (scenario == .moved || scenario == .interrupted ? [rows[0].text]:[]))
            print("PASS replay",model.rawValue,scenario)
            run(index+1)
        }
        c.fixtureReplay(socket){writes.append($0);return .sent("inserted")}
        if scenario == .moved {c.fixtureMove()}
        if scenario == .cancelled {c.cancel("cancel")}
    }
    DispatchQueue.main.asyncAfter(deadline:.now()+10){fatalError("Replay timeout")}
    run(0)
}
