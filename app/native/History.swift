import Foundation
import SQLite3

// One connection per archive. All production writes are serialized on the main actor.
final class HistoryStore {
    static let local=HistoryStore(url:URL.applicationSupportDirectory.appendingPathComponent("TiDoctor/tidoctor.sqlite"),
                                  legacy:URL.applicationSupportDirectory.appendingPathComponent("TaiYiYuan"))
    let url:URL
    let legacy:URL?
    private var db:OpaquePointer?
    private let fm=FileManager.default
    enum Problem:Error { case invalid, unavailable, sql(Int32) }
    init(url:URL,legacy:URL?=nil){self.url=url;self.legacy=legacy}
    deinit {sqlite3_close(db)}

    @discardableResult private func sql(_ query:String,_ args:[String?]=[]) throws -> [[String]] {
        guard let db else {throw Problem.unavailable}
        var p:OpaquePointer?
        guard sqlite3_prepare_v2(db,query,-1,&p,nil)==SQLITE_OK,let p else {throw Problem.sql(sqlite3_errcode(db))}
        defer {sqlite3_finalize(p)}
        for (i,value) in args.enumerated() {
            let index=Int32(i+1)
            let rc=value.map{sqlite3_bind_text(p,index,$0,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))} ?? sqlite3_bind_null(p,index)
            if rc != SQLITE_OK {throw Problem.sql(rc)}
        }
        var rows=[[String]]()
        while true {
            let rc=sqlite3_step(p)
            if rc==SQLITE_DONE {return rows}
            guard rc==SQLITE_ROW else {throw Problem.sql(rc)}
            rows.append((0..<sqlite3_column_count(p)).map {sqlite3_column_text(p,$0).map{String(cString:$0)} ?? ""})
        }
    }
    private func transaction(_ work:() throws -> Void) throws {
        try sql("BEGIN IMMEDIATE")
        do {try work();try sql("COMMIT")}
        catch {_ = try? sql("ROLLBACK");throw error}
    }
    static func json<T:Encodable>(_ value:T)throws ->String {
        let enc=JSONEncoder();enc.outputFormatting=[.sortedKeys]
        return String(decoding:try enc.encode(value),as:UTF8.self)
    }
    private func open() throws {
        if db != nil {return}
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        do {
            guard sqlite3_open_v2(url.path,&db,SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE,nil)==SQLITE_OK else {throw Problem.unavailable}
            sqlite3_busy_timeout(db,1500)
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
            try sql("PRAGMA trusted_schema=OFF")
            let version=try sql("PRAGMA user_version")[0][0]
            guard version=="0" || version=="1" || version=="2" else {throw Problem.invalid}
            try sql("PRAGMA journal_mode=WAL")
            try sql("PRAGMA synchronous=NORMAL")
            try sql("PRAGMA secure_delete=ON")
            if version=="0" {
                try transaction {
                    try sql("CREATE TABLE sessions(id TEXT PRIMARY KEY, updated REAL NOT NULL, turns TEXT NOT NULL)")
                    try sql("CREATE VIRTUAL TABLE search USING fts5(id UNINDEXED, body, tokenize='trigram')")
                    try sql("CREATE TABLE samples(time REAL PRIMARY KEY, cpu INTEGER, ram INTEGER, free INTEGER, total INTEGER)")
                    try sql("CREATE TABLE events(id TEXT PRIMARY KEY, time REAL, payload TEXT)")
                    try sql("CREATE INDEX event_time ON events(time)")
                    try sql("CREATE TABLE daily(day TEXT PRIMARY KEY, n INTEGER, cpu_avg REAL, cpu_max INTEGER, ram_avg REAL, ram_max INTEGER, free_min INTEGER)")
                    try sql("CREATE TABLE snapshots(kind TEXT, time REAL, payload TEXT, PRIMARY KEY(kind,time))")
                    try sql("CREATE TABLE pulses(time REAL, kind TEXT, payload TEXT, PRIMARY KEY(time,kind))")
                    try sql("CREATE TABLE usage(id TEXT PRIMARY KEY, time REAL, model TEXT, input INTEGER, output INTEGER, seconds REAL, tool TEXT)")
                    try sql("CREATE TABLE notes(id TEXT PRIMARY KEY, body TEXT)")
                    try migrate()
                    try sql("PRAGMA user_version=2")
                }
            } else if version=="1" {
                try transaction {
                    try sql("CREATE TABLE pulses(time REAL, kind TEXT, payload TEXT, PRIMARY KEY(time,kind))")
                    try sql("PRAGMA user_version=2")
                }
            }
        } catch {sqlite3_close(db);db=nil;throw error}
    }
    private func migrate()throws {
        guard let legacy else{return}
        let history=legacy.appendingPathComponent("Consultations/history.json")
        if fm.fileExists(atPath:history.path) {
            for turns in try JSONDecoder().decode([[Record]].self,from:Data(contentsOf:history)) {
                guard let first=turns.first else{throw Problem.invalid}
                try put(Consultation(first:first,turns:turns))
            }
        }
        let dir=legacy.appendingPathComponent("Monitor")
        if fm.fileExists(atPath:dir.path) {
            for file in try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil) {
                if file.lastPathComponent=="events.json" {
                    for e in try JSONDecoder().decode([MonitorEvent].self,from:Data(contentsOf:file)){try event(e)}
                } else if file.pathExtension=="jsonl",Int(file.deletingPathExtension().lastPathComponent) != nil {
                    for line in try Data(contentsOf:file).split(separator:10) {
                        try sample(JSONDecoder().decode(Reading.self,from:line))
                    }
                }
            }
        }
    }

    private func put(_ session:Consultation)throws {
        let id=session.id.uuidString
        try sql("INSERT OR REPLACE INTO sessions VALUES(?,?,?)",[id,String(session.date.timeIntervalSince1970),try Self.json(session.turns)])
        try sql("DELETE FROM search WHERE id=?",[id])
        let text=([session.title]+session.turns.flatMap{[$0.title,$0.result,$0.diagnosis ?? ""]}).joined(separator:"\n")
        try sql("INSERT INTO search VALUES(?,?)",[id,text])
    }
    func load()throws -> [Consultation] {
        try open()
        return try sql("SELECT id,turns FROM sessions ORDER BY updated DESC").map { row in
            let turns=try JSONDecoder().decode([Record].self,from:Data(row[1].utf8))
            guard let first=turns.first,first.id.uuidString==row[0] else{throw Problem.invalid}
            return Consultation(first:first,turns:turns)
        }
    }
    func save(_ session:Consultation)throws {try transaction{try put(session)}}
    func clearHistory()throws {
        try transaction {
            try sql("DELETE FROM sessions")
            try sql("DELETE FROM search")
        }
    }
    func matching(_ query:String)throws ->Set<String> {
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        let rows = q.count<3 ? try sql("SELECT id FROM search WHERE instr(lower(body),lower(?))>0",[q])
            : try sql("SELECT id FROM search WHERE search MATCH ?",["\""+q.replacingOccurrences(of:"\"",with:"\"\"")+"\""])
        return Set(rows.map{$0[0]})
    }
    func sample(_ r:Reading)throws {
        try sql("INSERT OR IGNORE INTO samples VALUES(?,?,?,?,?)",[String(r.time.timeIntervalSince1970),r.cpu.map(String.init),r.ram.map(String.init),String(r.free),String(r.total)])
    }
    func event(_ e:MonitorEvent)throws {
        try sql("INSERT OR IGNORE INTO events VALUES(?,?,?)",[e.id.uuidString,String(e.time.timeIntervalSince1970),try Self.json(e)])
    }
    func recent()throws -> ([Reading],[MonitorEvent]) {
        try open()
        let rows=try sql("SELECT printf('%.6f',time),cpu,ram,free,total FROM samples WHERE time>=? ORDER BY time",[String(Date().timeIntervalSince1970-86400)])
        let samples=try rows.map{row -> Reading in
            guard let t=Double(row[0]),let f=Int64(row[3]),let total=Int64(row[4]) else {throw Problem.invalid}
            return Reading(time:Date(timeIntervalSince1970:t),cpu:Int(row[1]),ram:Int(row[2]),free:f,total:total)
        }
        let events=try sql("SELECT payload FROM events ORDER BY time DESC LIMIT 200").map{try JSONDecoder().decode(MonitorEvent.self,from:Data($0[0].utf8))}
        return (samples,events)
    }
    func maintain(now:Date=Date())throws {
        let cutoff=Calendar.current.startOfDay(for:now).timeIntervalSince1970
        try transaction {
            try sql("""
                INSERT OR REPLACE INTO daily SELECT date(time,'unixepoch','localtime') AS d,count(*),avg(cpu),max(cpu),avg(ram),max(ram),min(CASE WHEN free>=0 THEN free END)
                FROM samples WHERE time<? AND date(time,'unixepoch','localtime') NOT IN (SELECT day FROM daily) GROUP BY d
                """,[String(cutoff)])
            try sql("DELETE FROM samples WHERE time<?",[String(cutoff-30*86400)])
        }
    }
    func snapshot(_ kind:String,_ payload:String,changedOnly:Bool=true)throws {
        if changedOnly,try sql("SELECT payload FROM snapshots WHERE kind=? ORDER BY time DESC LIMIT 1",[kind]).first?.first==payload {return}
        try sql("INSERT INTO snapshots VALUES(?,?,?)",[kind,String(Date().timeIntervalSince1970),payload])
        try sql("DELETE FROM snapshots WHERE kind=? AND time NOT IN (SELECT time FROM snapshots WHERE kind=? ORDER BY time DESC LIMIT 30)",[kind,kind])
    }
    func snapshotTimes()throws->[String:Date] {
        try open()
        return try sql("SELECT kind,max(time) FROM snapshots GROUP BY kind").reduce(into:[:]) {$0[$1[0]]=Date(timeIntervalSince1970:Double($1[1]) ?? 0)}
    }
    func pulse(_ report:PulseReport)throws {
        try open()
        try transaction {
            try sql("INSERT OR REPLACE INTO pulses VALUES(?,?,?)",[String(report.time.timeIntervalSince1970),report.trigger,try Self.json(report)])
            try sql("DELETE FROM pulses WHERE rowid NOT IN (SELECT rowid FROM pulses ORDER BY time DESC LIMIT 200)")
        }
    }
    func pulseCount()throws->Int {try sql("SELECT count(*) FROM pulses").first?.first.flatMap(Int.init) ?? 0}
    func hasCompletedPulse()throws->Bool {
        try open()
        let rows=try sql("""
            SELECT payload FROM pulses
            WHERE CASE WHEN json_valid(payload) THEN
                json_extract(payload,'$.finished') IS NOT NULL AND coalesce(json_extract(payload,'$.cancelled'),0)=0
            ELSE 0 END ORDER BY time DESC LIMIT 1
            """)
        return rows.contains { row in
            guard let report=try? JSONDecoder().decode(PulseReport.self,from:Data(row[0].utf8)) else{return false}
            return report.finished != nil && !report.cancelled && PulseCheck.routine.allSatisfy{report.checks[$0.rawValue] != nil}
                && report.checks.values.contains(where:{$0.isDone})
        }
    }
    func saveCheck(_ check:PulseCheck,_ outcome:CheckOutcome)throws {
        guard outcome.isDone else {return}
        try snapshot("pulse."+check.rawValue,try Self.json(outcome),changedOnly:false)
    }
    func latestChecks()throws->[PulseCheck:CheckOutcome] {
        try open()
        var result=[PulseCheck:CheckOutcome]()
        for check in PulseCheck.allCases {
            if let row=try sql("SELECT payload FROM snapshots WHERE kind=? ORDER BY time DESC LIMIT 1",["pulse."+check.rawValue]).first,
               let outcome=try? JSONDecoder().decode(CheckOutcome.self,from:Data(row[0].utf8)) {result[check]=outcome}
        }
        return result
    }
    func needsDisk()throws ->Bool {
        try sql("SELECT 1 FROM snapshots WHERE kind='disk' AND time>=? LIMIT 1",[String(Calendar.current.startOfDay(for:Date()).timeIntervalSince1970)]).isEmpty
    }
    func usage(_ id:UUID,_ answer:ConsultationAnswer,_ seconds:Double)throws {
        try sql("INSERT INTO usage VALUES(?,?,?,?,?,?,?)",[id.uuidString,String(Date().timeIntervalSince1970),answer.modelID,String(answer.input),String(answer.output),String(seconds),answer.tool])
    }
    func stats()throws ->String {
        let r=try sql("SELECT (SELECT count(*) FROM sessions),(SELECT count(*) FROM samples),(SELECT count(*) FROM events),(SELECT count(*) FROM snapshots),(SELECT count(*) FROM daily),coalesce(sum(input+output),0) FROM usage")[0]
        return "问诊 "+r[0]+" 次 · 采样 "+r[1]+" 条 · 事件 "+r[2]+" 条 · 快照 "+r[3]+" 份 · 日报 "+r[4]+" 天"
    }
    func trend()throws ->String {
        let rows=try sql("SELECT date(day),round(cpu_avg,1),CAST(cpu_max AS INTEGER),round(ram_avg,1),CAST(ram_max AS INTEGER),free_min FROM daily ORDER BY day DESC LIMIT 7")
        return rows.map{"\($0[0]) CPU 均值/峰值 \($0[1])%/\($0[2])%，内存 \($0[3])%/\($0[4])%，最低可用 "+capacity(Int64($0[5]) ?? -1)}.joined(separator:"\n")
    }
    func note()throws ->String {try sql("SELECT body FROM notes WHERE id='preferences'").first?.first ?? ""}
    func note(_ text:String)throws {try sql("INSERT OR REPLACE INTO notes VALUES('preferences',?)",[text])}
}

extension HistoryStore {
    private static let tables=["sessions","samples","events","snapshots","pulses","daily","usage","notes"]
    func export(to out:URL)throws {
        guard out.resolvingSymlinksInPath() != url.resolvingSymlinksInPath() else{throw Problem.invalid}
        let temp=out.deletingLastPathComponent().appendingPathComponent(UUID().uuidString+".sqlite")
        defer {try? fm.removeItem(at:temp)}
        try sql("VACUUM INTO ?",[temp.path])
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:temp.path)
        if fm.fileExists(atPath:out.path) {_=try fm.replaceItemAt(out,withItemAt:temp)}
        else {try fm.moveItem(at:temp,to:out)}
    }
    func importArchive(_ file:URL)throws {
        guard file.resolvingSymlinksInPath() != url.resolvingSymlinksInPath(),fm.fileExists(atPath:file.path) else{throw Problem.invalid}
        // Work on a private copy. Never install SQL definitions from a user-selected document.
        let temp=url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString+".sqlite")
        guard try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]).isRegularFile==true,try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else{throw Problem.invalid}
        try fm.copyItem(at:file,to:temp)
        defer {try? fm.removeItem(at:temp)}
        try sql("ATTACH DATABASE ? AS incoming",[temp.path])
        defer {_=try? sql("DETACH DATABASE incoming")}
        guard try sql("PRAGMA incoming.user_version")==[["2"]],try sql("PRAGMA incoming.quick_check")==[["ok"]] else{throw Problem.invalid}
        try transaction {
            for table in Self.tables {
                let definition="sqlite_master WHERE type='table' AND name=?"
                let schema=try sql("SELECT sql FROM main."+definition,[table])
                guard schema.count==1,try sql("SELECT sql FROM incoming."+definition,[table])==schema else{throw Problem.invalid}
                try sql("DELETE FROM main."+table)
                try sql("INSERT INTO main."+table+" SELECT * FROM incoming."+table)
            }
            try sql("DELETE FROM search")
            for session in try load(){try put(session)}
            _=try recent()
            _=try overview()
        }
    }
    func erase()throws {
        try transaction {
            for table in Self.tables {try sql("DELETE FROM "+table)}
            try sql("DELETE FROM search")
        }
        try sql("VACUUM")
        try sql("PRAGMA wal_checkpoint(TRUNCATE)")
    }
}

extension HistoryStore {
    func overview()throws ->String {
        var lines=[String]()
        for kind in ["hardware","software","disk"] {
            let rows=try sql("SELECT time,payload FROM snapshots WHERE kind=? ORDER BY time DESC LIMIT 2",[kind])
            guard let first=rows.first,let time=Double(first[0]) else{continue}
            let stamp=Date(timeIntervalSince1970:time).formatted(date:.abbreviated,time:.shortened)
            let payload=Data(first[1].utf8)
            let decoder=JSONDecoder()
            switch kind {
            case "hardware":
                let h=try decoder.decode(Hardware.self,from:payload)
                lines.append("硬件 · "+stamp+"\n"+h.machine+" · "+h.os+" · "+h.cpu+" · "+String(h.drivers.count)+" 项驱动")
            case "software":
                let apps=try decoder.decode([String:String].self,from:payload)
                var detail="软件 · "+stamp+"\n应用目录顶层共 "+String(apps.count)+" 项"
                if rows.count>1 {
                    let old=try decoder.decode([String:String].self,from:Data(rows[1][1].utf8))
                    let changed=Set(old.keys).union(apps.keys).filter{old[$0] != apps[$0]}.sorted()
                    for name in changed.prefix(10) {detail+="\n"+name+"  "+(old[name] ?? "未发现")+" → "+(apps[name] ?? "未发现")}
                }
                lines.append(detail)
            default:
                let disk=try decoder.decode(DiskReport.self,from:payload)
                lines.append("磁盘 · "+stamp+"\n"+disk.summary.components(separatedBy:"\n\n")[0])
            }
        }
        let days=try trend()
        if !days.isEmpty {lines.append("最近七个有采样的往日汇总\n"+days)}
        return lines.isEmpty ? "正在等待首份快照。":lines.joined(separator:"\n\n")
    }
    func clearLegacy()throws {
        guard let legacy else{return}
        let history=legacy.appendingPathComponent("Consultations/history.json")
        let monitor=legacy.appendingPathComponent("Monitor")
        if fm.fileExists(atPath:history.path) {try fm.removeItem(at:history)}
        if fm.fileExists(atPath:monitor.path) {
            for file in try fm.contentsOfDirectory(at:monitor,includingPropertiesForKeys:nil)
                where file.lastPathComponent=="events.json" || (file.pathExtension=="jsonl" && Int(file.deletingPathExtension().lastPathComponent) != nil) {
                if try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true {try fm.removeItem(at:file)}
            }
        }
    }
}
