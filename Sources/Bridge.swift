// Ponte de agentes (~/.pedroops/agent_bridge): lê os mesmos eventos que o Insight Notch, responde no mesmo
// formato e mantém o heartbeat vivo. Quem responder primeiro (notch ou Touch Bar) vence.

import Foundation

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let bridge = home.appendingPathComponent(".pedroops/agent_bridge", isDirectory: true)
    static let events = bridge.appendingPathComponent("events", isDirectory: true)
    static let responses = bridge.appendingPathComponent("responses", isDirectory: true)
    static let heartbeat = bridge.appendingPathComponent("heartbeat.json")
    static let claudeUsage = home.appendingPathComponent(".pedroops/claude_usage_cache.json")
}

struct BridgeEvent: Decodable {
    enum Kind: String, Decodable {
        case sessionStarted, working, permissionRequest, permissionResolved, question, completed, notification
    }

    let eventID: String
    let provider: String
    let kind: Kind
    let sessionID: String
    let threadID: String?
    let requestID: String?
    let title: String?
    let prompt: String?
    let cwd: String?
    let terminalBundleIdentifier: String?
    let createdAt: Date
    let expiresAt: Date?

    private enum CodingKeys: String, CodingKey {
        case eventID, provider, kind, sessionID, threadID, requestID, title, prompt, cwd
        case terminalBundleIdentifier, createdAt, expiresAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        eventID = try c.decode(String.self, forKey: .eventID)
        provider = try c.decode(String.self, forKey: .provider)
        kind = try c.decode(Kind.self, forKey: .kind)
        sessionID = try c.decode(String.self, forKey: .sessionID)
        threadID = try c.decodeIfPresent(String.self, forKey: .threadID)
        requestID = try c.decodeIfPresent(String.self, forKey: .requestID)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt)
        cwd = try c.decodeIfPresent(String.self, forKey: .cwd)
        terminalBundleIdentifier = try c.decodeIfPresent(String.self, forKey: .terminalBundleIdentifier)
        createdAt = Date(timeIntervalSince1970: Double(try c.decode(Int64.self, forKey: .createdAt)) / 1000)
        expiresAt = try c.decodeIfPresent(Int64.self, forKey: .expiresAt)
            .map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }

    var sessionKey: String { provider + "." + sessionID }
    var project: String? { cwd.map { URL(fileURLWithPath: $0).lastPathComponent } }
}

enum Bridge {
    /// Eventos já decodificados por nome de arquivo (acessado só pela fila de leitura, uma por vez).
    private static var cache: [String: BridgeEvent] = [:]

    /// Lê só os arquivos mais novos (nome = `<epoch ms>-<uuid>.json`), sem varrer a pasta toda.
    private static var listingStamp: Date?
    private static var listingEvents: [BridgeEvent] = []

    static func recentEvents(limit: Int = 400, maxAge: TimeInterval = 24 * 3600, now: Date = Date()) -> [BridgeEvent] {
        // A pasta tem milhares de arquivos: só relista quando ela mudou (arquivo novo/removido muda o mtime).
        let stamp = (try? FileManager.default.attributesOfItem(atPath: Paths.events.path))?[.modificationDate] as? Date
        if let stamp, stamp == listingStamp {
            return listingEvents.filter { now.timeIntervalSince($0.createdAt) <= maxAge }
        }
        let events = listEvents(limit: limit, maxAge: maxAge, now: now)
        listingStamp = stamp
        listingEvents = events
        return events
    }

    private static func listEvents(limit: Int, maxAge: TimeInterval, now: Date) -> [BridgeEvent] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: Paths.events.path) else { return [] }
        let decoder = JSONDecoder()
        let selected = names.filter { $0.hasSuffix(".json") }.sorted(by: >).prefix(limit)
        var nextCache: [String: BridgeEvent] = [:]
        let events = selected.compactMap { name -> BridgeEvent? in
            let event: BridgeEvent
            if let cached = cache[name] {
                event = cached
            } else {
                guard let data = FileManager.default.contents(atPath: Paths.events.appendingPathComponent(name).path),
                      let decoded = try? decoder.decode(BridgeEvent.self, from: data) else { return nil }
                event = decoded
            }
            nextCache[name] = event
            return now.timeIntervalSince(event.createdAt) <= maxAge ? event : nil
        }
        cache = nextCache
        return events.sorted { $0.createdAt < $1.createdAt }
    }

    static func writeHeartbeat(now: Date = Date()) {
        try? FileManager.default.createDirectory(at: Paths.bridge, withIntermediateDirectories: true)
        let body = "{\"updatedAt\":\(Int64(now.timeIntervalSince1970 * 1000))}"
        try? Data(body.utf8).write(to: Paths.heartbeat, options: .atomic)
    }

    static func hasPendingResponse(_ requestID: String) -> Bool {
        FileManager.default.fileExists(atPath: Paths.responses.appendingPathComponent(requestID + ".json").path)
    }

    static func respond(_ requestID: String, allow: Bool, now: Date = Date()) throws {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard !requestID.isEmpty, requestID.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try FileManager.default.createDirectory(at: Paths.responses, withIntermediateDirectories: true)
        let body = "{\"decision\":\"\(allow ? "allow" : "deny")\",\"respondedAt\":\(Int64(now.timeIntervalSince1970 * 1000))}"
        try Data(body.utf8).write(to: Paths.responses.appendingPathComponent(requestID + ".json"), options: .atomic)
    }
}
