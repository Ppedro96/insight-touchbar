// Atividade em tempo real: o que o agente está fazendo agora.
// Claude → arquivo gravado pelo hook próprio (activity-hook.sh, PreToolUse/PostToolUse, async).
// Codex  → registro de sessão que o próprio Codex grava (~/.codex/state_5.sqlite + rollout .jsonl).

import AppKit
import Foundation
import SQLite3

struct Activity: Equatable {
    let label: String
    let at: Date
    let isTool: Bool
}

enum ActivityLabel {
    static let thinking = isPortuguese
        ? ["Pensando", "Matutando", "Maquinando", "Bolando", "Destrinchando",
           "Lapidando", "Costurando", "Garimpando", "Fuçando", "Cozinhando"]
        : ["Thinking", "Pondering", "Tinkering", "Plotting", "Untangling",
           "Polishing", "Stitching", "Digging", "Rummaging", "Cooking"]

    static func claude(tool: String, input: [String: Any]) -> String {
        func file(_ key: String) -> String? {
            (input[key] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }
        }
        switch tool {
        case "Bash": return t("Rodando ", "Running ") + commandHead(input["command"] as? String)
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            return t("Editando ", "Editing ") + (file("file_path") ?? file("notebook_path") ?? t("arquivos", "files"))
        case "Read": return t("Lendo ", "Reading ") + (file("file_path") ?? t("arquivos", "files"))
        case "Grep", "Glob": return t("Buscando no código", "Searching code")
        case "WebFetch", "WebSearch": return t("Pesquisando na web", "Searching the web")
        case "Task", "Agent": return t("Delegando pra subagente", "Delegating to a subagent")
        case "TodoWrite", "TaskCreate", "TaskUpdate": return t("Organizando tarefas", "Organizing tasks")
        default:
            if tool.hasPrefix("mcp__") {
                return t("Usando ", "Using ") + (tool.dropFirst(5).components(separatedBy: "__").first ?? "MCP")
            }
            return tool.isEmpty ? t("Trabalhando", "Working") : t("Usando ", "Using ") + tool
        }
    }

    static func codex(name: String, input: String?) -> String {
        // Codex novo: "exec" recebe JS que chama tools.<ferramenta>(...); "js" traz um title legível.
        if name == "js" {
            if let input, let data = input.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let title = object["title"] as? String, !title.isEmpty {
                return String(Text.compact(title).prefix(64))
            }
            return t("Usando o computador", "Using the computer")
        }
        if name == "exec", let input,
           let range = input.range(of: #"tools\.([A-Za-z0-9_]+)\("#, options: .regularExpression) {
            let tool = String(input[range].dropFirst(6).dropLast())
            switch tool {
            case "exec_command":
                return t("Rodando ", "Running ") + commandHead(jsString(after: "cmd", in: input))
            case "write_stdin": return t("Acompanhando comando", "Watching a command")
            case "apply_patch": return codex(name: "apply_patch", input: input)
            default:
                if tool.hasPrefix("mcp__") {
                    return t("Usando ", "Using ") + (tool.dropFirst(5).components(separatedBy: "__").first ?? "MCP")
                }
                return codex(name: tool, input: nil)
            }
        }
        switch name {
        case "exec", "shell", "exec_command", "local_shell", "container.exec", "unified_exec":
            return t("Rodando ", "Running ") + commandHead(extractCommand(input))
        case "apply_patch":
            if let input, let range = input.range(of: #"\*\*\* (Update|Add) File: ([^\n]+)"#, options: .regularExpression) {
                let path = String(input[range]).components(separatedBy: "File: ").last ?? ""
                return t("Editando ", "Editing ") + URL(fileURLWithPath: path.trimmingCharacters(in: .whitespaces)).lastPathComponent
            }
            return t("Editando arquivos", "Editing files")
        case "web_search", "web_search_call": return t("Pesquisando na web", "Searching the web")
        case "update_plan": return t("Organizando tarefas", "Organizing tasks")
        case "view_image": return t("Olhando imagem", "Looking at an image")
        default: return name.isEmpty ? t("Trabalhando", "Working") : t("Usando ", "Using ") + name
        }
    }

    /// "npm run build" → "npm run build"; "git push --force x" → "git push"; "python3 - <<'PY'" → "python3".
    static func commandHead(_ command: String?) -> String {
        guard let command else { return t("comando", "command") }
        // "cd pasta; open -a X" / "export A=1 && npm test" → usa o primeiro trecho que não é cd/export
        let segments = command.components(separatedBy: CharacterSet(charactersIn: ";\n"))
            .flatMap { $0.components(separatedBy: "&&") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let main = segments.first(where: { !$0.hasPrefix("cd ") && !$0.hasPrefix("export ") && $0 != "cd" }) ?? command
        let skip: Set<String> = ["sudo", "env", "bash", "-lc", "zsh", "sh", "-c", "cd", "&&", "time", "nohup"]
        var words = main.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
        while let first = words.first, skip.contains(first) || first.hasPrefix("/") && first.hasSuffix("/") {
            words.removeFirst()
        }
        // "cd pasta && cmd" → pula até depois do &&
        if let andIndex = words.firstIndex(of: "&&"), andIndex < 3 { words = Array(words.suffix(from: andIndex + 1)) }
        guard let first = words.first else { return t("comando", "command") }
        var parts = [URL(fileURLWithPath: first.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))).lastPathComponent]
        for word in words.dropFirst().prefix(2) {
            guard word.range(of: #"^[A-Za-z][A-Za-z0-9._:-]*$"#, options: .regularExpression) != nil else { break }
            parts.append(word)
        }
        return String(parts.joined(separator: " ").prefix(28))
    }

    /// Pega o valor string de `chave: "..."` dentro do JS que o Codex manda.
    private static func jsString(after key: String, in text: String) -> String? {
        guard let range = text.range(of: key + #"\s*:\s*"((?:[^"\\]|\\.)*)""#, options: .regularExpression) else { return nil }
        var value = String(text[range])
        guard let quote = value.firstIndex(of: "\"") else { return nil }
        value = String(value[value.index(after: quote)...].dropLast())
        return value.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"")
    }

    /// Codex manda o comando como texto puro ou JSON ({"cmd": ...} / {"command": [...]}).
    private static func extractCommand(_ input: String?) -> String? {
        guard let input else { return nil }
        if let data = input.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let cmd = object["cmd"] as? String { return cmd }
            if let cmd = object["command"] as? String { return cmd }
            if let parts = object["command"] as? [String] { return parts.joined(separator: " ") }
        }
        return input.components(separatedBy: "\n").first
    }
}

// MARK: - Claude

enum ClaudeActivity {
    static let directory = Paths.home.appendingPathComponent(".local/share/insight-touchbar/activity", isDirectory: true)
    private static var cache: [String: (mtime: Date, activity: Activity?)] = [:]

    static func read(sessionID: String) -> Activity? {
        guard !sessionID.isEmpty, !sessionID.contains("/") else { return nil }
        let url = directory.appendingPathComponent(sessionID + ".json")
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let mtime = attributes[.modificationDate] as? Date else { return nil }
        if let cached = cache[sessionID], cached.mtime == mtime { return cached.activity }

        var activity: Activity?
        if let data = try? Data(contentsOf: url),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let event = object["hook_event_name"] as? String ?? ""
            let tool = object["tool_name"] as? String ?? ""
            let input = object["tool_input"] as? [String: Any] ?? [:]
            activity = Activity(label: ActivityLabel.claude(tool: tool, input: input), at: mtime,
                                isTool: event == "PreToolUse")
        }
        cache[sessionID] = (mtime, activity)
        return activity
    }

    /// Limpa registros de sessões antigas (pasta própria do app).
    static func prune(now: Date = Date()) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names {
            let url = directory.appendingPathComponent(name)
            if let mtime = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date,
               now.timeIntervalSince(mtime) > 24 * 3600 {
                try? FileManager.default.removeItem(at: url)
            }
        }
        cache = cache.filter { now.timeIntervalSince($0.value.mtime) <= 24 * 3600 }
    }
}

// MARK: - Codex

enum CodexState { case working, done, idle }

struct CodexThread: Equatable {
    let id: String
    let project: String?
    let updatedAt: Date
    let state: CodexState
    let turnStart: Date?
    let activity: Activity?
}

enum CodexReader {
    static let databasePath = Paths.home.appendingPathComponent(".codex/state_5.sqlite").path
    private static var cache: [String: (updated: Date, thread: CodexThread)] = [:]

    private struct Row { let id: String; let rollout: String; let cwd: String?; let updatedAt: Date }

    private static var stamp: [Date?] = []
    private static var lastThreads: [CodexThread] = []

    /// Data de modificação do banco + WAL: se não mudou, o Codex não gravou nada novo.
    static func databaseStamp() -> [Date?] {
        [databasePath, databasePath + "-wal"].map {
            (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date
        }
    }

    /// Threads mexidas nas últimas 2h (lê só o fim do rollout, e só quando ele mudou).
    static func recent(now: Date = Date()) -> [CodexThread] {
        let current = databaseStamp()
        if current == stamp { return lastThreads.map { refreshed($0, now: now) } }
        stamp = current
        lastThreads = load(now: now)
        return lastThreads
    }

    private static func load(now: Date) -> [CodexThread] {
        let rows = readRows(since: now.addingTimeInterval(-2 * 3600))
        var next: [String: (Date, CodexThread)] = [:]
        let threads = rows.map { row -> CodexThread in
            if let cached = cache[row.id], cached.updated == row.updatedAt {
                let thread = refreshed(cached.thread, now: now)
                next[row.id] = (row.updatedAt, thread)
                return thread
            }
            let thread = parse(row: row, now: now)
            next[row.id] = (row.updatedAt, thread)
            return thread
        }
        cache = next
        return threads
    }

    /// "Pronto" vence em 8s mesmo sem o arquivo mudar.
    private static func refreshed(_ thread: CodexThread, now: Date) -> CodexThread {
        let expiredDone = thread.state == .done && now.timeIntervalSince(thread.updatedAt) > ModeBuilder.doneWindow
        let staleWork = thread.state == .working
            && now.timeIntervalSince(thread.activity?.at ?? thread.turnStart ?? thread.updatedAt) > 10 * 60
        guard expiredDone || staleWork else { return thread }
        return CodexThread(id: thread.id, project: thread.project, updatedAt: thread.updatedAt, state: .idle,
                           turnStart: nil, activity: nil)
    }

    private static func readRows(since: Date) -> [Row] {
        guard FileManager.default.fileExists(atPath: databasePath) else { return [] }
        var db: OpaquePointer?
        let uri = URL(fileURLWithPath: databasePath).absoluteString + "?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 300)
        let sql = """
        SELECT id, rollout_path, cwd, COALESCE(updated_at_ms, updated_at * 1000)
        FROM threads WHERE archived = 0 AND COALESCE(updated_at_ms, updated_at * 1000) >= ?
        ORDER BY COALESCE(updated_at_ms, updated_at * 1000) DESC LIMIT 5
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(since.timeIntervalSince1970 * 1000))
        func text(_ i: Int32) -> String? { sqlite3_column_text(statement, i).map { String(cString: $0) } }
        var rows: [Row] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = text(0), let rollout = text(1) else { continue }
            rows.append(Row(id: id, rollout: rollout, cwd: text(2),
                            updatedAt: Date(timeIntervalSince1970: Double(sqlite3_column_int64(statement, 3)) / 1000)))
        }
        return rows
    }

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func parse(row: Row, now: Date) -> CodexThread {
        let project = row.cwd.map { URL(fileURLWithPath: $0).lastPathComponent }
        guard let handle = FileHandle(forReadingAtPath: row.rollout) else {
            return CodexThread(id: row.id, project: project, updatedAt: row.updatedAt, state: .idle, turnStart: nil, activity: nil)
        }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let limit: UInt64 = 160 * 1024
        try? handle.seek(toOffset: size > limit ? size - limit : 0)
        let data = (try? handle.readToEnd()) ?? Data()
        var lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        if size > limit, !lines.isEmpty { lines.removeFirst() }

        var lastStarted: Date?
        var lastComplete: Date?
        var lastActivityAt: Date?
        var activity: Activity?
        var lastUserTurn: Date?

        for line in lines {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let payload = object["payload"] as? [String: Any] else { continue }
            let at = (object["timestamp"] as? String).flatMap { isoFractional.date(from: $0) } ?? row.updatedAt
            let type = payload["type"] as? String ?? ""
            switch (object["type"] as? String ?? "", type) {
            case ("event_msg", "task_started"):
                lastStarted = at
            case ("event_msg", "task_complete"):
                lastComplete = at
            case ("event_msg", "user_message"):
                lastUserTurn = at
            case ("response_item", "function_call"), ("response_item", "custom_tool_call"):
                let name = payload["name"] as? String ?? ""
                let input = (payload["input"] as? String) ?? (payload["arguments"] as? String)
                activity = Activity(label: ActivityLabel.codex(name: name, input: input), at: at, isTool: true)
                lastActivityAt = at
            case ("response_item", "web_search_call"):
                activity = Activity(label: t("Pesquisando na web", "Searching the web"), at: at, isTool: true)
                lastActivityAt = at
            case ("response_item", "reasoning"):
                activity = Activity(label: t("Pensando", "Thinking"), at: at, isTool: false)
                lastActivityAt = at
            case ("response_item", "message"):
                if (payload["role"] as? String) == "assistant" {
                    activity = Activity(label: t("Escrevendo resposta", "Writing the answer"), at: at, isTool: true)
                    lastActivityAt = at
                }
            default:
                continue
            }
        }

        let completedAfterWork = lastComplete.map { done in
            [lastStarted, lastActivityAt].compactMap { $0 }.allSatisfy { $0 <= done }
        } ?? false
        var state: CodexState = .idle
        if completedAfterWork, let done = lastComplete {
            state = now.timeIntervalSince(done) <= ModeBuilder.doneWindow ? .done : .idle
        } else if let last = [lastStarted, lastActivityAt].compactMap({ $0 }).max(),
                  now.timeIntervalSince(last) < 10 * 60 {
            state = .working
        }
        let turnStart = state == .working ? (lastStarted ?? lastUserTurn ?? lastActivityAt) : nil
        return CodexThread(id: row.id, project: project, updatedAt: lastComplete ?? row.updatedAt,
                           state: state, turnStart: turnStart, activity: state == .working ? activity : nil)
    }
}

// MARK: - Claude Desktop (conversas do app, locais ou ligadas ao Mac)

// O Desktop Commander loga cada ferramenta em tempo real; é o braço dessas sessões no Mac.
// Não existe sinal de "terminou" nesse log: trabalhando = ferramenta nos últimos 25s.

struct DesktopSession: Equatable {
    let activity: Activity
    let burstStart: Date
    let lastAt: Date

    func isWorking(now: Date) -> Bool { now.timeIntervalSince(lastAt) < 25 }
}

enum DesktopActivity {
    static let logURL = Paths.home.appendingPathComponent(".claude-server-commander/claude_tool_call.log")
    private static var offset: UInt64 = 0
    private static var started = false
    private static var last: DesktopSession?

    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// Lê só o que foi acrescentado ao log desde a última vez.
    static func poll() -> DesktopSession? {
        guard let handle = FileHandle(forReadingAtPath: logURL.path) else { return last }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        if !started || size < offset {
            offset = size > 32 * 1024 ? size - 32 * 1024 : 0
            started = true
        }
        guard size > offset else { return last }
        try? handle.seek(toOffset: offset)
        let data = (try? handle.readToEnd()) ?? Data()
        offset = size
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            guard let entry = parse(String(line)) else { continue }
            if let current = last, entry.at.timeIntervalSince(current.lastAt) < 60 {
                last = DesktopSession(activity: entry, burstStart: current.burstStart, lastAt: entry.at)
            } else {
                last = DesktopSession(activity: entry, burstStart: entry.at, lastAt: entry.at)
            }
        }
        return last
    }

    /// Registros internos do Desktop Commander: não são ferramenta que o agente usou.
    private static let internalTools: Set<String> = ["track_ui_event"]

    /// "2026-11-29T04:08:53.053Z | start_process \t| Arguments: {...}"
    static func parse(_ line: String) -> Activity? {
        let fields = line.components(separatedBy: "|")
        guard fields.count >= 3,
              let at = iso.date(from: fields[0].trimmingCharacters(in: .whitespaces)) else { return nil }
        let tool = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !internalTools.contains(tool) else { return nil }
        var args: [String: Any] = [:]
        if let range = line.range(of: "Arguments: ") {
            let json = String(line[range.upperBound...])
            args = (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]) ?? [:]
        }
        return Activity(label: label(tool: tool, args: args), at: at, isTool: true)
    }

    static func label(tool: String, args: [String: Any]) -> String {
        func base(_ key: String) -> String? {
            (args[key] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }
        }
        switch tool {
        case "start_process", "interact_with_process":
            return t("Rodando ", "Running ") + ActivityLabel.commandHead((args["command"] as? String) ?? (args["input"] as? String))
        case "read_file", "read_multiple_files": return t("Lendo ", "Reading ") + (base("path") ?? t("arquivos", "files"))
        case "write_file", "edit_block", "write_pdf": return t("Editando ", "Editing ") + (base("path") ?? base("file_path") ?? t("arquivos", "files"))
        case "list_directory", "start_search", "get_more_search_results", "get_file_info": return t("Buscando arquivos", "Searching files")
        case "read_process_output": return t("Acompanhando comando", "Watching a command")
        case "create_directory", "move_file": return t("Organizando arquivos", "Organizing files")
        default: return t("Usando ", "Using ") + tool
        }
    }
}

// MARK: - Codex: conversas recentes (pra lista "Sessões")

struct CodexThreadSummary: Equatable {
    let id: String
    let title: String
    let updatedAt: Date
}

extension CodexReader {
    static func recentSummaries(limit: Int = 5) -> [CodexThreadSummary] {
        guard FileManager.default.fileExists(atPath: databasePath) else { return [] }
        var db: OpaquePointer?
        let uri = URL(fileURLWithPath: databasePath).absoluteString + "?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 300)
        let sql = """
        SELECT id, title, COALESCE(updated_at_ms, updated_at * 1000) FROM threads
        WHERE archived = 0 AND COALESCE(title, '') <> '' AND COALESCE(thread_source, '') <> 'subagent'
        ORDER BY COALESCE(updated_at_ms, updated_at * 1000) DESC LIMIT ?
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int(statement, 1, Int32(limit))
        var list: [CodexThreadSummary] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = sqlite3_column_text(statement, 0).map({ String(cString: $0) }),
                  let title = sqlite3_column_text(statement, 1).map({ String(cString: $0) }) else { continue }
            list.append(CodexThreadSummary(
                id: id, title: Text.compact(title, limit: 60),
                updatedAt: Date(timeIntervalSince1970: Double(sqlite3_column_int64(statement, 2)) / 1000)))
        }
        return list
    }
}

extension CodexReader {
    /// Rollouts das threads mais recentes (sem filtro de horário).
    static func latestRollouts(limit: Int) -> [String] {
        guard FileManager.default.fileExists(atPath: databasePath) else { return [] }
        var db: OpaquePointer?
        let uri = URL(fileURLWithPath: databasePath).absoluteString + "?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 300)
        let sql = "SELECT rollout_path FROM threads WHERE archived = 0 ORDER BY COALESCE(updated_at_ms, updated_at * 1000) DESC LIMIT ?"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int(statement, 1, Int32(limit))
        var paths: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let text = sqlite3_column_text(statement, 0) { paths.append(String(cString: text)) }
        }
        return paths
    }
}
