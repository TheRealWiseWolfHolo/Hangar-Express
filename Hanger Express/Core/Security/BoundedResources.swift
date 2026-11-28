import Foundation

nonisolated enum ResourceLimitError: Error, LocalizedError, Equatable {
    case tooLarge, invalidContent, unsafeImage

    var errorDescription: String? {
        switch self {
        case .tooLarge: AppLocalizer.string("The downloaded content exceeds the app's safety limit.")
        case .invalidContent: AppLocalizer.string("The downloaded content could not be validated.")
        case .unsafeImage: AppLocalizer.string("This image exceeds the app's safety limits.")
        }
    }
}

nonisolated enum ResourceLimits {
    static let jsonBytes = 8 * 1_024 * 1_024
    static let imageBytes = 16 * 1_024 * 1_024
    static let htmlBytes = 16 * 1_024 * 1_024
    static let feedCacheBytes = 12 * 1_024 * 1_024
    static let snapshotBytes = 64 * 1_024 * 1_024
    static let svgBytes = 1_024 * 1_024
    static let sourceImageEdge = 16_384
    static let sourceImagePixels = 32_000_000
    static let outputImageEdge = 2_048
    static let processedImageDiskBytes = 256 * 1_024 * 1_024
    static let feedDiskBytes = 32 * 1_024 * 1_024
}

/// Uses the supplied session and task delegate, preserving its cookie, redirect,
/// authentication, metrics and URLProtocol policies. Limits decoded received bytes,
/// including when Content-Length is absent, compressed, or misleading.
nonisolated enum BoundedHTTP {
    enum Content: Sendable, Equatable { case any, json, image }

    @concurrent static func data(
        for request: URLRequest, session: URLSession,
        delegate: (any URLSessionTaskDelegate)? = nil,
        maximumBytes: Int = ResourceLimits.jsonBytes, content: Content = .any
    ) async throws -> (Data, URLResponse) {
        try Task.checkCancellation()
        guard maximumBytes > 0 else { throw ResourceLimitError.tooLarge }
        let (bytes, response) = try await session.bytes(for: request, delegate: delegate)
        let task = bytes.task
        defer { task.cancel() }
        return try await withTaskCancellationHandler {
            let status = (response as? HTTPURLResponse)?.statusCode
            if request.httpMethod?.uppercased() != "HEAD", status != 304, status != 204,
               response.expectedContentLength > Int64(maximumBytes) { throw ResourceLimitError.tooLarge }
            try validateType(response, content: content)
            var data = Data()
            data.reserveCapacity(min(maximumBytes, max(0, Int(min(response.expectedContentLength, 65_536)))))
            for try await byte in bytes {
                guard data.count < maximumBytes else { throw ResourceLimitError.tooLarge }
                if data.count % 65_536 == 0 { try Task.checkCancellation() }
                data.append(byte)
            }
            try Task.checkCancellation()
            if content == .json, !data.isEmpty { try BoundedJSON.validate(data) }
            return (data, response)
        } onCancel: { task.cancel() }
    }

    private static func validateType(_ response: URLResponse, content: Content) throws {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return }
        // HTTPURLResponse can synthesize text/plain when no header was sent.
        // Only a declared type is a policy claim; legacy untyped payloads still
        // go through the bounded JSON/image decoder before being accepted.
        let declared = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type")
        let type = declared?.split(separator: ";", maxSplits: 1).first?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let type, !type.isEmpty, type != "application/octet-stream" else { return }
        let valid: Bool
        switch content {
        case .any: valid = true
        case .json: valid = type == "application/json" || type == "text/json" || type.hasSuffix("+json")
        case .image: valid = type.hasPrefix("image/")
        }
        guard valid else { throw ResourceLimitError.invalidContent }
    }
}

nonisolated enum BoundedFile {
    static func read(_ url: URL, maximumBytes: Int) throws -> Data {
        guard maximumBytes >= 0, maximumBytes < Int.max else { throw ResourceLimitError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount: min(65_536, maximumBytes - data.count + 1)), !chunk.isEmpty {
            guard chunk.count <= maximumBytes - data.count else { throw ResourceLimitError.tooLarge }
            data.append(chunk)
        }
        return data
    }
}

/// Structural preflight before allocating a decoded remote JSON object graph.
/// Syntax and schema validation remain the responsibility of the existing decoder.
nonisolated enum BoundedJSON {
    static func read(_ url: URL, maximumBytes: Int = ResourceLimits.jsonBytes, maximumTokens: Int = 500_000) throws -> Data {
        let data = try BoundedFile.read(url, maximumBytes: maximumBytes)
        try validate(data, maximumBytes: maximumBytes, maximumTokens: maximumTokens)
        return data
    }

    static func validate(_ data: Data, maximumBytes: Int = ResourceLimits.jsonBytes, maximumTokens: Int = 500_000, maximumStringBytes: Int = 1_024 * 1_024) throws {
        guard data.count <= maximumBytes else { throw ResourceLimitError.tooLarge }
        var depth = 0, tokens = 0, stringBytes = 0
        var inString = false, escaped = false
        for byte in data {
            if inString {
                stringBytes += 1
                guard stringBytes <= maximumStringBytes else { throw ResourceLimitError.tooLarge }
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { inString = false }
                continue
            }
            switch byte {
            case 34: inString = true; stringBytes = 0; tokens += 1
            case 123, 91: depth += 1; tokens += 1
            case 125, 93: depth -= 1
            case 44, 58: tokens += 1
            default: break
            }
            guard depth >= 0, depth <= 64, tokens <= maximumTokens else { throw ResourceLimitError.tooLarge }
        }
        guard !inString, depth == 0 else { throw ResourceLimitError.invalidContent }
    }
}
