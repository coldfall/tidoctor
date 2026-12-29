import Foundation

struct PrintJob:Identifiable,Equatable {
    let id:String
    let owner:String
    let fingerprint:String
}

enum PrintQueueParser {
    static func jobs(_ output:String,owner:String)->[PrintJob] {
        output.split(separator:"\n").compactMap { line in
            let fields=line.split(whereSeparator:{$0.isWhitespace})
            guard fields.count>=3,String(fields[1])==owner else{return nil}
            let id=String(fields[0])
            guard id.range(of:#"^[A-Za-z0-9][A-Za-z0-9_.-]*-[0-9]+$"#,options:.regularExpression) != nil else{return nil}
            return PrintJob(id:id,owner:owner,fingerprint:String(line))
        }
    }
}
