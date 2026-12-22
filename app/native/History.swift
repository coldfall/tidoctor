import Foundation

struct HistoryStore {
    let url:URL
    static let local=HistoryStore(url:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("TaiYiYuan/Consultations/history.json"))

    func load() throws -> [Consultation] {
        let data:Data
        do {data=try Data(contentsOf:url)}
        catch CocoaError.fileReadNoSuchFile {return []}
        return try JSONDecoder().decode([[Record]].self,from:data).compactMap { turns in
            guard let first=turns.first else{return nil}
            return Consultation(first:first,turns:turns)
        }
    }

    func save(_ records:[Consultation]) throws {
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,
                                                attributes:[.posixPermissions:0o700])
        let data=try JSONEncoder().encode(records.map(\.turns))
        try data.write(to:url,options:.atomic)
    }
}
