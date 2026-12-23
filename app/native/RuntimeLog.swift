import Foundation

// Operational events only. Never pass questions, answers, credentials or diagnostic values.
enum RuntimeLog {
    private static let lock = NSLock()
    private static let directory = URL.applicationSupportDirectory.appendingPathComponent("TiDoctor", isDirectory: true)
    private static let file = directory.appendingPathComponent("runtime.log")
    private static let backup = directory.appendingPathComponent("runtime.previous.log")

    static func write(_ event:String) {
        lock.lock()
        defer { lock.unlock() }
        do {
            let fm = FileManager.default
            try fm.createDirectory(at:directory, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
            if let attributes = try? fm.attributesOfItem(atPath:file.path),
               let size = attributes[.size] as? NSNumber, size.intValue >= 5_000_000 {
                if fm.fileExists(atPath:backup.path) { try fm.removeItem(at:backup) }
                try fm.moveItem(at:file, to:backup)
            }
            if !fm.fileExists(atPath:file.path) {
                guard fm.createFile(atPath:file.path, contents:nil, attributes:[.posixPermissions:0o600]) else { return }
            }
            let handle = try FileHandle(forWritingTo:file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            let line = ISO8601DateFormatter().string(from:Date()) + " " + event + "\n"
            try handle.write(contentsOf:Data(line.utf8))
        } catch {
            NSLog("TiDoctor runtime log unavailable: %@", String(describing:type(of:error)))
        }
    }
}
