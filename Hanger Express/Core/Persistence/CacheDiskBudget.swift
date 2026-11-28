import Foundation

/// Owned by a single cache actor. The index avoids a directory traversal per
/// image; pruning runs only when the next write would exceed the disk budget.
nonisolated struct CacheDiskBudget {
    let directory: URL
    let maximumBytes: Int
    private var files: [URL: (bytes: Int, modified: Date)]?
    private var totalBytes = 0

    init(directory: URL, maximumBytes: Int) {
        self.directory = directory
        self.maximumBytes = max(0, min(maximumBytes, Int.max - 4_095))
    }

    mutating func write(_ data: Data, to url: URL) throws {
        guard data.count <= maximumBytes, maximumBytes > 0 else { throw ResourceLimitError.tooLarge }
        let allocation = max(4_096, ((data.count + 4_095) / 4_096) * 4_096)
        guard allocation <= maximumBytes else { throw ResourceLimitError.tooLarge }
        try prepare(excluding: url, incomingBytes: allocation)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        totalBytes += allocation - (files?[url]?.bytes ?? 0)
        files?[url] = (allocation, .now)
    }

    mutating func enforce() throws { try prepare(excluding: directory, incomingBytes: 0) }
    mutating func invalidateIndex() { files = nil; totalBytes = 0 }

    private mutating func prepare(excluding incoming: URL, incomingBytes: Int) throws {
        if files == nil {
            files = try scan()
            totalBytes = 0
            for value in (files ?? [:]).values {
                let (sum, overflow) = totalBytes.addingReportingOverflow(value.bytes)
                guard !overflow else { throw ResourceLimitError.tooLarge }
                totalBytes = sum
            }
        }
        guard let files else { return }
        var total = totalBytes - (files[incoming]?.bytes ?? 0)
        let available = maximumBytes - incomingBytes
        let maximumFiles = incomingBytes == 0 || files[incoming] != nil ? 8_192 : 8_191
        guard total > available || files.count > maximumFiles else { return }
        for (url, value) in files.sorted(by: { $0.value.modified < $1.value.modified }) where (total > available || (self.files?.count ?? 0) > maximumFiles) && url != incoming {
            do { try FileManager.default.removeItem(at: url) }
            catch let error as CocoaError where error.code == .fileNoSuchFile { }
            self.files?.removeValue(forKey: url)
            total = max(0, total - value.bytes)
            totalBytes = max(0, totalBytes - value.bytes)
        }
        guard total <= available, (self.files?.count ?? 0) <= maximumFiles else { throw ResourceLimitError.tooLarge }
    }

    private func scan() throws -> [URL: (bytes: Int, modified: Date)] {
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else { return [:] }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = manager.enumerator(at: directory, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]) else { throw CocoaError(.fileReadUnknown) }
        var result: [URL: (bytes: Int, modified: Date)] = [:]
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: Set(keys))
            if values.isSymbolicLink == true { enumerator.skipDescendants(); continue }
            if values.isRegularFile == true {
                let rawSize = max(0, values.fileSize ?? 0)
                guard rawSize <= maximumBytes else { try manager.removeItem(at: url); continue }
                let size = max(4_096, ((rawSize + 4_095) / 4_096) * 4_096)
                if size > maximumBytes || result.count >= 8_192 {
                    try manager.removeItem(at: url)
                    continue
                }
                result[url] = (size, values.contentModificationDate ?? .distantPast)
            }
        }
        return result
    }
}
