import Foundation

// All or nothing: never stitch parts of a reply into the dictation.
enum PolishGuard {
    struct Decision {
        let text:String
        let edit:EditOutcome
        var suggestion:String? = nil
    }

    private static let answer=try! NSRegularExpression(pattern:
        #"^(好的，我来|我可以帮你|以下是|当然可以[，。！]|我来帮你|作为[一名]*AI|很抱歉|抱歉[，。]|润色后|校对后|答案是|Sure[,!]|Here is|\x60{3}|\{")"#)
    // Ignore immediate stutters. Never compare the following character: it
    // could be the very typo the model fixed (e.g. 错别自 -> 错别字).
    private static let negative=try! NSRegularExpression(pattern:
        #"(不要|不能|不|没|别|勿|禁止|无需|未|无|(?i:\b(?:never|no|not|don't|cannot)\b))(?:\1)*"#)
    private static func negatives(_ text:String)->[String] {
        let s=text.lowercased()
        return negative.matches(in:s,range:NSRange(s.startIndex...,in:s)).map {
            (s as NSString).substring(with:$0.range(at:1))
        }
    }
    // Compare content, never paste a reconstruction. Repeated clauses can include
    // prohibitions, so collapse the whole repeated phrase before counting them.
    private static let repeated=try! NSRegularExpression(pattern:#"(.{2,32}?)\1+"#)
    private static let numbers=try! NSRegularExpression(pattern:#"[+−-]?[0-9]+(?:[.][0-9]+)*[%％]?"#)
    private static let english=try! NSRegularExpression(pattern:#"(?i)\b(?:never|no|not|don't|cannot|can't|won't|shouldn't)\b"#)
    private static func matches(_ pattern:NSRegularExpression,in text:String)->[String] {
        let ns=text as NSString
        return pattern.matches(in:text,range:NSRange(location:0,length:ns.length)).map{ns.substring(with:$0.range).lowercased()}
    }
    private static func comparison(_ input:String)->String {
        // Mark lexical uses before dropping punctuation: “那个，别删” is not “个别”.
        let marked=input.lowercased().replacingOccurrences(of:#"([特分区级性个类识差鉴离告辨])别"#,with:"$1別",options:.regularExpression)
        let s=marked.filter{($0.isLetter || $0.isNumber) && !"嗯呃".contains($0)}
            .replacingOccurrences(of:"没有办法",with:"无法").replacingOccurrences(of:"没办法",with:"无法")
            .replacingOccurrences(of:"没有",with:"没")
        return repeated.stringByReplacingMatches(in:s,range:NSRange(s.startIndex...,in:s),withTemplate:"$1")
    }
    // Compare actual negations, never a fixed number of characters after them.
    // Keep an explicit recipient change distinct from ordinary filler cleanup.
    private static let recipient=try! NSRegularExpression(pattern:
        #"(?:不要|不能|(?<![特分区级性个类识差鉴离告辨])别|勿|禁止)(?:发给|发送给|转给|交给|寄给|分享给)(?:这个|那个|该)?([\p{Han}A-Za-z0-9]+)"#)
    private static func changedRecipient(_ a:String,_ b:String)->Bool {
        func targets(_ text:String)->[String] {
            let ns=text as NSString
            let values=recipient.matches(in:text,range:NSRange(location:0,length:ns.length))
                .map{ns.substring(with:$0.range(at:1)).lowercased()}
            return values.reduce(into:[String]()){if $0.last != $1 {$0.append($1)}}
        }
        let before=targets(a),after=targets(b)
        guard before.count==after.count else{return false}
        return zip(before,after).contains{!$0.hasPrefix($1) && !$1.hasPrefix($0)}
    }
    // A prohibition can move intact to the wrong clause. Check order only
    // on shared, unambiguous phrases, not on fillers or exact word offsets.
    private static func ordered(_ a:String,_ b:String)->Bool {
        func anchors(_ value:String)->[String:Int] {
            let letters=Array(value)
            var index=[String:Int]()
            guard letters.count>=6 else{return index}
            for i in 5..<letters.count {
                let fragment=String(letters[(i-5)...i])
                index[fragment]=index[fragment]==nil ? i : -1
            }
            return index
        }
        let source=anchors(a),result=anchors(b)
        var last = -1
        for (phrase,i) in result.sorted(by:{$0.value<$1.value}) where i>=0 {
            guard let pos=source[phrase],pos>=0 else{continue}
            if pos+16<last {return false}
            last=max(last,pos)
        }
        return true
    }
    // Only fail widespread rewriting or a missing ending. A single local run
    // of edits (including long restarts) is not evidence of an incorrect reply.
    private static func covers(_ a:String,_ b:String)->Bool {
        let x=Array(a),y=Array(b)
        guard x.count>=3,y.count>=3 else{return a==b}
        if a.hasPrefix(b) && y.count*4<x.count*3 {return false}
        let known=Set((2..<y.count).map{String(y[($0-2)...$0])})
        var missed=0,run=0
        for i in 2..<x.count {
            if known.contains(String(x[(i-2)...i])) {run=0}
            else {missed+=1;run+=1}
        }
        return missed*2<=x.count && run<max(24,x.count/5)
    }
    static func reason(_ output:String,for draft:String)->String? {
        if output.utf8.count>16384 {return tr("回复过长","Reply too long")}
        let a=draft.filter{$0.isLetter || $0.isNumber}.count
        let long=a>=80
        if output.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0) &&
            !(long && ($0=="\n" || $0=="\r" || $0=="\t"))}) {
            return tr("含异常控制字符","Unexpected control characters")
        }
        if let m=answer.firstMatch(in:output,range:NSRange(output.startIndex...,in:output)),
           !draft.hasPrefix((output as NSString).substring(with:m.range)) {return tr("疑似代答","Possible answer")}
        if let mark=draft.last,"？?".contains(mark), !output.contains(where:{"？?".contains($0)}) {
            return tr("问句可能被改写","Question changed")
        }
        let b=output.filter{$0.isLetter || $0.isNumber}.count
        guard b>0 && b<=a+max(5,a/2) else{return tr("篇幅异常","Unexpected length")}
        if !long {
            if a>=12 && b*3<a {return tr("篇幅异常","Unexpected length")}
            return negatives(draft)==negatives(output) ? nil:tr("否定词有变化","Negation changed")
        }
        if matches(numbers,in:draft) != matches(numbers,in:output) {return tr("数字有变化","Numbers changed")}
        let source=comparison(draft),result=comparison(output)
        if matches(english,in:draft) != matches(english,in:output) || negatives(source) != negatives(result) {
            return tr("否定词有变化","Negation changed")
        }
        if source==result {return nil}
        if changedRecipient(draft,output) {return tr("接收对象有变化","Recipient changed")}
        guard covers(source,result) && covers(result,source) else{return tr("疑似大段改写或截断","Possible rewrite or truncation")}
        guard ordered(source,result) else{return tr("语句顺序有变化","Clause order changed")}
        return nil
    }

    static func resolve(_ output:String?,for draft:String)->Decision {
        guard let output,!output.isEmpty else{return Decision(text:draft,edit:.failed)}
        if output==draft {return Decision(text:draft,edit:.unchanged)}
        guard output.utf8.count<=16384 else{return Decision(text:draft,edit:.rejected)}
        guard reason(output,for:draft)==nil else{
            return Decision(text:draft,edit:.rejected,suggestion:output)
        }
        // Keep automatic insertion single-paragraph even if the model adds line breaks.
        let clean=output.contains(where:{$0.isNewline || $0=="\t"}) ? Format.paragraph(output):output
        return Decision(text:clean,edit:clean==draft ? .unchanged:.polished)
    }
}
