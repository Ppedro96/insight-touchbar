// Uso semanal do Claude, do Codex e do Antigravity.
// Regra: todo número carrega a hora em que foi lido na fonte. Passou de 15 min sem leitura nova,
// a tela mostra como antigo (cinza), nunca como se fosse o valor de agora.

import Foundation

struct UsageSnapshot: Equatable {
    let fiveHour: Int?
    let fiveHourReset: Date?
    let week: Int?
    let weekReset: Date?
    /// Hora da leitura na fonte (não a hora em que apareceu na tela).
    let readAt: Date?
    /// A própria fonte avisou que o valor está velho.
    var flaggedOld = false

    static let maxAge: TimeInterval = 15 * 60

    func isStale(now: Date = Date()) -> Bool {
        guard !flaggedOld, let readAt else { return true }
        return now.timeIntervalSince(readAt) > Self.maxAge
    }

    /// "22h", "40m" — idade da leitura.
    func age(now: Date = Date()) -> String? {
        guard let readAt else { return nil }
        let minutes = max(0, Int(now.timeIntervalSince(readAt) / 60))
        if minutes < 60 { return "\(minutes)m" }
        return minutes < 48 * 60 ? "\(minutes / 60)h" : "\(minutes / 1440)d"
    }

    /// Janela que já renovou desde a leitura volta pra zero.
    func effective(now: Date = Date()) -> UsageSnapshot {
        func value(_ v: Int?, _ reset: Date?) -> Int? {
            guard let v else { return nil }
            if let reset, now >= reset { return 0 }
            return v
        }
        return UsageSnapshot(fiveHour: value(fiveHour, fiveHourReset), fiveHourReset: fiveHourReset,
                             week: value(week, weekReset), weekReset: weekReset,
                             readAt: readAt, flaggedOld: flaggedOld)
    }

    /// Número único pro uso compacto: a semana, ou a janela mais cheia pra quem liga a de 5h.
    var headline: Int? {
        UserDefaults.standard.bool(forKey: "show5h") ? [fiveHour, week].compactMap { $0 }.max() : week ?? fiveHour
    }
}

struct UsageFailure: Error { let reason: String }

/// Um provedor na tela, na ordem em que aparece.
struct ProviderUsage {
    let kind: MascotKind
    let name: String
    let usage: UsageSnapshot?
}

// MARK: - Claude (cache que o Insight Notch atualiza)

enum ClaudeUsage {
    private struct Cache: Decodable {
        let session5hPercent: Int?
        let session5hResetsAt: Date?
        let weekly7dPercent: Int?
        let weekly7dResetsAt: Date?
        let isStale: Bool?
        let lastUpdated: Date?
    }

    static func read(from url: URL = Paths.claudeUsage, now: Date = Date()) -> UsageSnapshot? {
        guard let data = FileManager.default.contents(atPath: url.path),
              let cache = try? JSONDecoder().decode(Cache.self, from: data) else { return nil }
        return UsageSnapshot(
            fiveHour: cache.session5hPercent, fiveHourReset: cache.session5hResetsAt,
            week: cache.weekly7dPercent, weekReset: cache.weekly7dResetsAt,
            readAt: cache.lastUpdated, flaggedOld: cache.isStale ?? false).effective(now: now)
    }
}

// MARK: - Codex

enum CodexUsage {
    /// Leitura ao vivo recente ganha. Sem ela, vale a mais nova entre a última ao vivo e o registro local:
    /// o registro só sabe do que rodou neste Mac, e o Codex pode estar gastando em outra máquina.
    static func read(now: Date = Date()) -> UsageSnapshot? {
        choose(live: live(), local: { local(now: now) }, now: now)
    }

    static func choose(live: UsageSnapshot?, local: () -> UsageSnapshot?, now: Date) -> UsageSnapshot? {
        if let live, let at = live.readAt, now.timeIntervalSince(at) < 6 * 60 { return live.effective(now: now) }
        return [live, local()].compactMap { $0 }
            .max { ($0.readAt ?? .distantPast) < ($1.readAt ?? .distantPast) }?
            .effective(now: now)
    }

    /// As duas fontes têm o mesmo formato com nomes de campo diferentes.
    static func windows(_ limits: [String: Any], used: String, minutes: String, reset: String,
                        readAt: Date?) -> UsageSnapshot? {
        var five: (Int, Date?)?
        var week: (Int, Date?)?
        for key in ["primary", "secondary"] {
            guard let window = limits[key] as? [String: Any],
                  let percent = (window[used] as? NSNumber)?.doubleValue else { continue }
            let length = (window[minutes] as? NSNumber)?.intValue ?? 0
            let end = (window[reset] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            let entry = (min(100, max(0, Int(percent.rounded()))), end)
            if length <= 600 { five = entry } else { week = entry }
        }
        guard five != nil || week != nil else { return nil }
        return UsageSnapshot(fiveHour: five?.0, fiveHourReset: five?.1, week: week?.0, weekReset: week?.1, readAt: readAt)
    }
}

// MARK: - Codex: registro local (limites que o próprio Codex grava a cada resposta)

extension CodexUsage {
    private static var stamp: [Date?] = []
    private static var lastLocal: UsageSnapshot?

    private static func local(now: Date) -> UsageSnapshot? {
        let current = CodexReader.databaseStamp()
        if current == stamp, let lastLocal { return lastLocal }
        stamp = current
        lastLocal = CodexReader.latestRollouts(limit: 3).compactMap(readRollout).max {
            ($0.readAt ?? .distantPast) < ($1.readAt ?? .distantPast)
        }
        return lastLocal
    }

    private static func readRollout(path: String) -> UsageSnapshot? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let limit: UInt64 = 512 * 1024
        try? handle.seek(toOffset: size > limit ? size - limit : 0)
        return parseRollout(String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self))
    }

    static func parseRollout(_ text: String) -> UsageSnapshot? {
        for line in text.split(separator: "\n").reversed() where line.contains("\"rate_limits\"") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let payload = object["payload"] as? [String: Any],
                  let limits = payload["rate_limits"] as? [String: Any],
                  ["codex", nil].contains(limits["limit_id"] as? String) else { continue }
            let at = (object["timestamp"] as? String).flatMap { DesktopActivity.iso.date(from: $0) }
            if let usage = windows(limits, used: "used_percent", minutes: "window_minutes", reset: "resets_at", readAt: at) {
                return usage
            }
        }
        return nil
    }
}

// MARK: - Codex: uso ao vivo da conta (o mesmo app-server que o app do Codex usa)

extension CodexUsage {
    private static let lock = NSLock()
    private static var liveValue: UsageSnapshot?

    static func live() -> UsageSnapshot? {
        lock.lock(); defer { lock.unlock() }
        return liveValue
    }

    static var executable: URL? {
        let roots = ["/Applications/ChatGPT.app", "/Applications/Codex.app"]
        let candidates = roots.map { $0 + "/Contents/Resources/codex-cli/bin/codex" }
            + roots.map { $0 + "/Contents/Resources/codex" }
            + ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
        return candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }).map { URL(fileURLWithPath: $0) }
    }

    /// Roda `codex app-server`, pede account/rateLimits/read e encerra (≈1s, chamar em fila de fundo).
    @discardableResult
    static func refreshLive(executable: URL? = CodexUsage.executable, timeout: TimeInterval = 8) -> Result<UsageSnapshot, UsageFailure> {
        guard let executable else { return .failure(UsageFailure(reason: "codex não encontrado")) }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["app-server", "--listen", "stdio://"]
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = Paths.home.path
        process.environment = environment
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        let bufferLock = NSLock()
        var buffer = Data()
        func answer() -> Substring? {
            bufferLock.lock(); defer { bufferLock.unlock() }
            guard let end = buffer.lastIndex(of: 0x0A) else { return nil } // só linha completa
            return String(decoding: buffer[...end], as: UTF8.self).split(separator: "\n").first { $0.contains("\"id\":2") }
        }
        let ready = DispatchSemaphore(value: 0)
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                handle.readabilityHandler = nil
                ready.signal()
                return
            }
            bufferLock.lock()
            buffer.append(chunk)
            bufferLock.unlock()
            if answer() != nil { ready.signal() }
        }
        do { try process.run() } catch { return .failure(UsageFailure(reason: "codex não abriu")) }
        let request = """
        {"id":1,"method":"initialize","params":{"clientInfo":{"name":"insight-touchbar","title":"Insight Touch Bar","version":"1"},"capabilities":{}}}
        {"method":"initialized","params":{}}
        {"id":2,"method":"account/rateLimits/read","params":null}

        """
        try? input.fileHandleForWriting.write(contentsOf: Data(request.utf8))
        let timedOut = ready.wait(timeout: .now() + timeout) == .timedOut
        output.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { process.terminate() }

        guard let line = answer() else {
            return .failure(UsageFailure(reason: timedOut ? "sem resposta em \(Int(timeout))s" : "codex fechou sem responder"))
        }
        guard let usage = parseLive(String(line), readAt: Date()) else {
            return .failure(UsageFailure(reason: "resposta sem limites (sessão do Codex caiu?)"))
        }
        lock.lock()
        liveValue = usage
        lock.unlock()
        return .success(usage)
    }

    static func parseLive(_ line: String, readAt: Date) -> UsageSnapshot? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let result = object["result"] as? [String: Any],
              let limits = ((result["rateLimitsByLimitId"] as? [String: Any])?["codex"] as? [String: Any])
                ?? (result["rateLimits"] as? [String: Any]) else { return nil }
        return windows(limits, used: "usedPercent", minutes: "windowDurationMins", reset: "resetsAt", readAt: readAt)
    }
}

// MARK: - Antigravity (só o limite, e só pra quem configurar)

/// O `agy` não tem um jeito leve de informar a cota, então a leitura vem de um comando seu:
/// ~/.config/insight-touchbar/antigravity (executável), que imprime
/// {"week": 42.5, "resetsAt": 1800000000, "readAt": 1799990000} com as horas em segundos Unix.
enum AntigravityUsage {
    static let command = Paths.home.appendingPathComponent(".config/insight-touchbar/antigravity")
    static var isConfigured: Bool { FileManager.default.isExecutableFile(atPath: command.path) }

    static func refresh(command: URL = AntigravityUsage.command, timeout: TimeInterval = 15) -> Result<UsageSnapshot, UsageFailure> {
        let process = Process()
        process.executableURL = command
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return .failure(UsageFailure(reason: "comando não abriu")) }
        let stop = DispatchWorkItem { process.terminate() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: stop)
        let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        stop.cancel()
        if process.terminationReason == .uncaughtSignal { return .failure(UsageFailure(reason: "sem resposta em \(Int(timeout))s")) }
        guard process.terminationStatus == 0 else { return .failure(UsageFailure(reason: "comando saiu com erro \(process.terminationStatus)")) }
        guard let usage = parse(data) else { return .failure(UsageFailure(reason: "resposta fora do formato")) }
        return .success(usage)
    }

    static func parse(_ data: Data) -> UsageSnapshot? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let week = (object["week"] as? NSNumber)?.doubleValue else { return nil }
        func date(_ key: String) -> Date? {
            guard let seconds = (object[key] as? NSNumber)?.doubleValue, seconds > 0 else { return nil }
            return Date(timeIntervalSince1970: seconds)
        }
        return UsageSnapshot(fiveHour: nil, fiveHourReset: nil, week: min(100, max(0, Int(week.rounded()))),
                             weekReset: date("resetsAt"), readAt: date("readAt"))
    }
}
