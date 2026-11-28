import Foundation
import ImageIO

nonisolated enum RemoteImagePolicy {
    static func validate(_ data: Data) throws {
        guard !data.isEmpty, data.count <= ResourceLimits.imageBytes else { throw ResourceLimitError.tooLarge }
        if data.isLikelySVGImageData {
            guard data.count <= ResourceLimits.svgBytes else { throw ResourceLimitError.tooLarge }
            try SafeSVG.validate(data)
            return
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) <= 200,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else {
            throw ResourceLimitError.unsafeImage
        }
        try validateDimensions(width: width, height: height)
    }

    static func validateDimensions(width: Double, height: Double) throws {
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              width <= Double(ResourceLimits.sourceImageEdge), height <= Double(ResourceLimits.sourceImageEdge),
              width * height <= Double(ResourceLimits.sourceImagePixels) else { throw ResourceLimitError.unsafeImage }
    }

    static func outputSize(_ size: CGSize?) -> CGSize {
        guard let size else { return CGSize(width: ResourceLimits.outputImageEdge, height: ResourceLimits.outputImageEdge) }
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return CGSize(width: 1, height: 1) }
        let ratio = min(1, CGFloat(ResourceLimits.outputImageEdge) / max(size.width, size.height))
        return CGSize(width: max(1, (size.width * ratio).rounded(.down)), height: max(1, (size.height * ratio).rounded(.down)))
    }
}

/// SVG images render in an offline, script-free image document. This preflight
/// also bounds XML depth, nodes, path data and expanded <use> graphs before WebKit.
private nonisolated final class SafeSVG: NSObject, XMLParserDelegate {
    private static let urlExpression = try! NSRegularExpression(pattern: #"(?i)url\s*\(([^)]*)\)"#)
    private var failed = false
    private var depth = 0
    private var nodes = 0
    private var stack: [String?] = []
    private var identifiers: Set<String> = []
    private var costs: [String: Int] = ["\u{0}": 0]
    private var references: [String: [String]] = [:]
    private var referenceEdges = 0
    private var rootSeen = false
    private var styleDepth: Int?
    private var stylesheet = ""
    private var textBytes = 0

    static func validate(_ data: Data) throws {
        guard let text = String(data: data, encoding: .utf8),
              text.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil,
              text.range(of: "<!ENTITY", options: .caseInsensitive) == nil,
              text.range(of: #"(?i)\b(?:filter|backdrop-filter)\s*:"#, options: .regularExpression) == nil else { throw ResourceLimitError.unsafeImage }
        let delegate = SafeSVG()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), !delegate.failed, delegate.rootSeen else { throw ResourceLimitError.unsafeImage }
        var visiting: Set<String> = [], memo: [String: Int] = [:]
        _ = try delegate.expandedCost("\u{0}", visiting: &visiting, memo: &memo, depth: 0)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String]) {
        let name = elementName.lowercased()
        let allowed: Set<String> = ["svg", "g", "path", "rect", "circle", "ellipse", "line", "polygon", "polyline", "defs",
            "lineargradient", "radialgradient", "stop", "clippath", "mask", "title", "desc", "style", "text", "tspan", "pattern", "symbol", "use"]
        depth += 1; nodes += 1
        guard allowed.contains(name), depth <= 64, nodes <= 5_000 else { reject(parser); return }
        if depth == 1 {
            guard name == "svg" else { reject(parser); return }
            rootSeen = true
            if let box = attributes["viewBox"] {
                let parts = box.split { $0 == "," || $0.isWhitespace }
                let values = parts.compactMap { Double($0) }
                guard parts.count == 4, values.count == 4, values.allSatisfy(\.isFinite),
                      (try? RemoteImagePolicy.validateDimensions(width: values[2], height: values[3])) != nil else { reject(parser); return }
            }
            for key in ["width", "height"] {
                if let raw = attributes[key] {
                    let number = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    let isPercent = number.hasSuffix("%")
                    let digits = isPercent ? String(number.dropLast()) : (number.hasSuffix("px") ? String(number.dropLast(2)) : number)
                    guard let value = Double(digits), value.isFinite, value > 0,
                          value <= (isPercent ? 100 : Double(ResourceLimits.sourceImageEdge)) else {
                        reject(parser); return
                    }
                }
            }
        }
        let identifier = attributes["id"]
        if let identifier {
            guard identifier != "\u{0}", identifier.utf8.count <= 256, identifiers.insert(identifier).inserted else { reject(parser); return }
            costs[identifier] = 0
        }
        stack.append(identifier)
        let owners = ["\u{0}"] + stack.compactMap { $0 }
        if name == "style" { styleDepth = depth; stylesheet = "" }
        let cost = 1 + attributes.values.reduce(0) { $0 + $1.utf8.count } / 128
        for owner in owners { costs[owner, default: 0] += cost }
        for (key, value) in attributes {
            let key = key.lowercased()
            guard value.utf8.count <= 65_536, !key.hasPrefix("on"), key != "filter", !value.contains("\\"),
                  !value.contains("/*"), !Self.hasExpensiveCSS(value) else { reject(parser); return }
            if key == "href" || key == "xlink:href" {
                guard ["use", "lineargradient", "radialgradient", "pattern"].contains(name),
                      value.hasPrefix("#"), value.utf8.count > 1, value.utf8.count <= 257 else { reject(parser); return }
                guard addReference(String(value.dropFirst()), owners: owners, parser: parser) else { return }
            }
            // Include paint, clip, mask and pattern references in the expansion
            // graph too; <use> is not the only way to create recursive artwork.
            let matches = Self.urlExpression.matches(in: value, range: NSRange(value.startIndex..., in: value))
            if value.lowercased().contains("url"), matches.isEmpty,
               value.range(of: #"(?i)url\s*\("#, options: .regularExpression) != nil { reject(parser); return }
            for match in matches {
                guard let range = Range(match.range(at: 1), in: value) else { reject(parser); return }
                let target = value[range].trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                guard target.hasPrefix("#"), target.utf8.count > 1, target.utf8.count <= 257 else { reject(parser); return }
                guard addReference(String(target.dropFirst()), owners: owners, parser: parser) else { return }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBytes += string.utf8.count
        guard textBytes <= 65_536 else { reject(parser); return }
        if styleDepth != nil {
            stylesheet += string
            if stylesheet.utf8.count > 16_384 { reject(parser) }
        }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard let string = String(data: CDATABlock, encoding: .utf8) else { reject(parser); return }
        self.parser(parser, foundCharacters: string)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if styleDepth == depth {
            // Keep ordinary class/color rules. Resource references belong in
            // presentation attributes so their expansion can be bounded above.
            guard !stylesheet.contains("\\"), !stylesheet.contains("/*"), !stylesheet.contains("@"),
                  !Self.hasExpensiveCSS(stylesheet),
                  stylesheet.range(of: #"(?i)url\s*\("#, options: .regularExpression) == nil,
                  stylesheet.filter({ $0 == "{" }).count <= 256 else { reject(parser); return }
            styleDepth = nil; stylesheet = ""
        }
        depth -= 1
        if !stack.isEmpty { stack.removeLast() }
    }

    private static func hasExpensiveCSS(_ value: String) -> Bool {
        value.range(of: #"(?i)\b(?:filter|backdrop-filter|animation(?:-[a-z]+)?|transition(?:-[a-z]+)?)\s*:"#,
                    options: .regularExpression) != nil
    }

    private func addReference(_ target: String, owners: [String], parser: XMLParser) -> Bool {
        guard owners.count <= 20_000 - referenceEdges else { reject(parser); return false }
        referenceEdges += owners.count
        for owner in owners { references[owner, default: []].append(target) }
        return true
    }

    private func reject(_ parser: XMLParser) { failed = true; parser.abortParsing() }

    private func expandedCost(_ id: String, visiting: inout Set<String>, memo: inout [String: Int], depth: Int) throws -> Int {
        if let value = memo[id] { return value }
        guard depth <= 32, visiting.insert(id).inserted else { throw ResourceLimitError.unsafeImage }
        defer { visiting.remove(id) }
        var total = costs[id, default: 0]
        guard total <= 20_000 else { throw ResourceLimitError.unsafeImage }
        for target in references[id, default: []] {
            let value = try expandedCost(target, visiting: &visiting, memo: &memo, depth: depth + 1)
            guard value <= 20_000 - total else { throw ResourceLimitError.unsafeImage }
            total += value
        }
        memo[id] = total
        return total
    }
}
