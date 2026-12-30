import Foundation

/// Worker-local NSError relationships. No raw error is retained by the resulting value.
enum DebugBundleExceptionEvidence {
    static func capture(error: Error?, name: String, message: String, stack: String,
        unavailableReason: String = "unsupported", redactor: DebugBundleRedactor) -> JSONValue? {
        let snapshot = Snapshot(redactor)
        _ = snapshot.add(error, depth: 0, root: (name, message, stack))
        let graph: JSONValue = .object(["version": .number(1), "runtime": .string("swift"), "root_id": .number(0),
            "nodes": .array(snapshot.nodes.map(JSONValue.object)), "truncated": .bool(snapshot.truncated),
            "unavailable_reason": snapshot.unsafe ? .string("unsafe") : error == nil ? .string(unavailableReason) : .null])
        guard let safe = sanitizeExceptionEvidenceBlock(graph, redactor: redactor) else { return nil }
        return DebugBundleAcceptingJSONSize.bytes(safe) <= 31_000 ? safe : nil
    }

    static func clip(_ text: String, _ maximum: Int) -> String {
        var count = 0
        var end = text.startIndex
        for scalar in text.unicodeScalars {
            let width = scalar.utf8.count
            if count + width > maximum { break }
            count += width
            end = text.unicodeScalars.index(after: end)
        }
        return String(text[..<end])
    }

    private final class Snapshot {
        var nodes: [[String: JSONValue]] = []
        var truncated = false, unsafe = false
        private var ids: [ObjectIdentifier: Int] = [:]
        private var active = Set<ObjectIdentifier>()
        private var remaining = 22_000
        private let redactor: DebugBundleRedactor
        init(_ redactor: DebugBundleRedactor) { self.redactor = redactor }

        private func text(_ raw: String, _ maximum: Int) -> String {
            let bound = min(maximum, remaining)
            let clipped = DebugBundleExceptionEvidence.clip(raw, bound)
            let safe = redactor.sanitizeJSON(.string(clipped)).stringValue ?? "Unavailable"
            let result = DebugBundleExceptionEvidence.clip(safe, bound)
            if clipped != raw || result != safe { truncated = true }
            remaining -= result.utf8.count
            return result
        }

        func add(_ raw: Any?, depth: Int, root: (String, String, String)? = nil) -> Int? {
            guard depth <= 4 else { truncated = true; return nil }
            // Checking the concrete type precedes any NSError bridge or overridable accessor.
            let native: NSError? = raw.flatMap { type(of: $0) == NSError.self ? ($0 as! NSError) : nil }
            let identity = native.map(ObjectIdentifier.init)
            if let identity {
                if active.contains(identity) { truncated = true; return nil }
                if let existing = ids[identity] {
                    if fits(existing, depth: depth, path: []) { return existing }
                    truncated = true; return nil
                }
            }
            guard nodes.count < 8 else { truncated = true; return nil }
            let id = nodes.count
            if let identity { ids[identity] = id; active.insert(identity) }
            defer { if let identity { active.remove(identity) } }
            let known = native.map(debugBundleSafeErrorPayload)
            let name = root?.0 ?? known?["domain"]?.stringValue ?? "Unavailable underlying error"
            let message = root?.1 ?? known?["message"]?.stringValue ?? "Underlying error details unavailable"
            if raw != nil && native == nil { unsafe = true }
            var node: [String: JSONValue] = ["id": .number(Double(id)), "name": .string(text(name, 256)),
                "message": .string(text(message, 2048)), "stack": .null,
                "trace_origin": .string(root == nil ? "unavailable" : "capture"),
                "parsing_status": .string("unavailable"), "frames": .array([]), "relationships": .array([])]
            nodes.append(node)
            if let stack = root?.2, !stack.isEmpty {
                let source = DebugBundleExceptionEvidence.clip(stack, 16_384)
                let lines = source.split(separator: "\n", omittingEmptySubsequences: true)
                var frames: [JSONValue] = []
                for line in lines.prefix(128) {
                    guard frames.count < 32 else { truncated = true; break }
                    let input = DebugBundleExceptionEvidence.clip(String(line), 2048)
                    guard let function = DebugBundleExceptionEvidence.parsedFunction(input) else { continue }
                    let frame: JSONValue = .object(["function": .string(text(function, 256)), "file": .null,
                        "line": .null, "column": .null,
                        "classification": .string(function.contains("DebugBundle") ? "sdk" : "unknown")])
                    let bytes = DebugBundleAcceptingJSONSize.bytes(frame)
                    guard bytes <= remaining else { truncated = true; break }
                    remaining -= bytes; frames.append(frame)
                }
                if source != stack || lines.count > 128 { truncated = true }
                node["frames"] = .array(frames)
                node["parsing_status"] = .string(truncated ? "truncated" : frames.isEmpty ? "unparsed" : "parsed")
            }
            nodes[id] = node
            var relationships: [JSONValue] = []
            func edge(_ value: Any?, _ kind: String) {
                guard let value else { return }
                guard relationships.count < 5 else { truncated = true; return }
                guard let child = add(value, depth: depth + 1) else { return }
                let relationship: JSONValue = .object(["kind": .string(kind), "target_id": .number(Double(child))])
                if !relationships.contains(relationship) { relationships.append(relationship) }
            }
            if let native {
                let info = native.userInfo
                if info.count <= 50 {
                    edge(info[NSUnderlyingErrorKey], "cause")
                    if let multiple = info[NSMultipleUnderlyingErrorsKey] {
                        if debugBundleIsSafeFoundationValue(multiple), let array = multiple as? NSArray {
                            if array.count > 5 { truncated = true }
                            for index in 0..<min(array.count, 5) { edge(array.object(at: index), "aggregate") }
                        } else { unsafe = true }
                    }
                } else { truncated = true }
            }
            nodes[id]["relationships"] = .array(relationships)
            return id
        }

        private func fits(_ id: Int, depth: Int, path: Set<Int>) -> Bool {
            guard depth <= 4, !path.contains(id) else { return false }
            var next = path; next.insert(id)
            return (nodes[id]["relationships"]?.arrayValue ?? []).allSatisfy {
                guard let child = $0.objectValue?["target_id"]?.intValue else { return false }
                return fits(child, depth: depth + 1, path: next)
            }
        }

    }
    private static func isAsciiWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0D || byte == 0x0A
    }
    private static func isAsciiDigit(_ byte: UInt8) -> Bool {
        byte >= 0x30 && byte <= 0x39
    }
    private static func isAsciiHexDigit(_ byte: UInt8) -> Bool {
        (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x46) || (byte >= 0x61 && byte <= 0x66)
    }

    /// Linear O(n) parser for Apple callStackSymbols lines (including binary names containing spaces).
    /// Format: `<ws>?<digits><ws><module><ws>0x<hex><ws><symbol><ws>+<ws><digits><ws>?`
    static func parsedFunction(_ line: String) -> String? {
        let bytes = Array(line.utf8)
        let count = bytes.count
        var start = 0
        var end = count
        while start < end && isAsciiWhitespace(bytes[start]) { start += 1 }
        while end > start && isAsciiWhitespace(bytes[end - 1]) { end -= 1 }

        // Leading frame index digits + whitespace
        let digitStart = start
        while start < end && isAsciiDigit(bytes[start]) { start += 1 }
        guard start > digitStart else { return nil }
        let wsAfterIndex = start
        while start < end && isAsciiWhitespace(bytes[start]) { start += 1 }
        guard start > wsAfterIndex else { return nil }

        // Trailing `<ws>+<ws><offset_digits>`
        let offsetEnd = end
        while end > start && isAsciiDigit(bytes[end - 1]) { end -= 1 }
        guard end < offsetEnd else { return nil }
        let wsBeforeOffset = end
        while end > start && isAsciiWhitespace(bytes[end - 1]) { end -= 1 }
        guard end < wsBeforeOffset else { return nil }
        guard end > start && bytes[end - 1] == 0x2B else { return nil } // '+'
        end -= 1
        let wsBeforePlus = end
        while end > start && isAsciiWhitespace(bytes[end - 1]) { end -= 1 }
        guard end < wsBeforePlus else { return nil }

        // Scan linearly for `<ws>0x<hex><ws>` after at least one non-whitespace module character.
        var cursor = start
        var sawModuleChar = false
        while cursor < end {
            if !isAsciiWhitespace(bytes[cursor]) {
                sawModuleChar = true
                cursor += 1
                continue
            }
            while cursor < end && isAsciiWhitespace(bytes[cursor]) { cursor += 1 }
            if sawModuleChar && cursor + 2 < end && bytes[cursor] == 0x30 && bytes[cursor + 1] == 0x78 {
                var hexCursor = cursor + 2
                while hexCursor < end && isAsciiHexDigit(bytes[hexCursor]) { hexCursor += 1 }
                if hexCursor > cursor + 2 && hexCursor < end && isAsciiWhitespace(bytes[hexCursor]) {
                    var fnStart = hexCursor
                    while fnStart < end && isAsciiWhitespace(bytes[fnStart]) { fnStart += 1 }
                    guard fnStart < end else { return nil }
                    return String(decoding: bytes[fnStart..<end], as: UTF8.self)
                }
            }
        }
        return nil
    }
}
