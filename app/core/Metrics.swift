import Foundation

struct Reading:Codable,Equatable {
    let time:Date
    let cpu:Int?
    let ram:Int?
    let free:Int64
    let total:Int64
    var used:Int? { total>0 ? Int((100-100*Double(free)/Double(total)).rounded()):nil }
    static let empty=Reading(time:.distantPast,cpu:nil,ram:nil,free:-1,total:0)
}
func pct(_ value:Int?)->String { value.map{"\($0)%"} ?? "—" }
func capacity(_ bytes:Int64)->String {bytes<0 ? "—":String(format:"%.1f GB",Double(bytes)/1e9)}
// Physical memory specifications conventionally use powers of two.
func memoryCapacity(_ bytes:UInt64)->String {
    let gib=Double(bytes)/1_073_741_824
    if gib.rounded()==gib {return String(format:"%.0f GB",gib)}
    return String(format:"%.1f GB",gib)
}

struct MonitorEvent:Codable,Identifiable {
    var id=UUID()
    let time:Date
    let text:String
    let warning:Bool
}
struct Rules {
    var counts=[0,0,0],high=[false,false,false]
    mutating func evaluate(_ r:Reading)->[MonitorEvent] {
        var events=[MonitorEvent]()
        for (i,v) in [r.cpu,r.ram,r.used].enumerated(){
            guard let value=v else{counts[i]=0;continue}
            let limit=[90,90,95][i],name=["CPU","内存","系统盘"][i]
            counts[i]=value>=limit ? counts[i]+1:0
            if !high[i] && counts[i]>=3 {
                high[i]=true
                events.append(MonitorEvent(time:r.time,text:"\(name)占用连续 3 次达到或超过 \(limit)%（当前 \(value)%）",warning:true))
            } else if high[i] && value<limit-5 {
                high[i]=false
                events.append(MonitorEvent(time:r.time,text:"\(name)占用已降至 \(value)%",warning:false))
            }
        }
        return events
    }
}
