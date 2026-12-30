// O que a Touch Bar deve mostrar agora, a partir dos eventos da ponte, do Codex e do Claude Desktop.

import Foundation

struct SessionInfo: Equatable {
    let key: String
    let provider: String
    let project: String?
    let detail: String?
    let updatedAt: Date
    let terminal: String?
    let threadID: String?

    init(_ e: BridgeEvent) {
        key = e.sessionKey
        provider = e.provider
        project = e.project
        detail = e.prompt.map { Text.compact($0) }
        updatedAt = e.createdAt
        terminal = e.terminalBundleIdentifier
        threadID = e.threadID
    }

    init(key: String, provider: String, project: String?, detail: String?, updatedAt: Date,
         terminal: String?, threadID: String?) {
        self.key = key
        self.provider = provider
        self.project = project
        self.detail = detail
        self.updatedAt = updatedAt
        self.terminal = terminal
        self.threadID = threadID
    }

    var sessionID: String { String(key.split(separator: ".", maxSplits: 1).last ?? "") }
}

struct Approval: Equatable {
    let requestID: String
    let tool: String
    let detail: String
    /// Calculado com o texto inteiro do pedido; `detail` é só o que cabe na barra.
    let risky: Bool
    let session: SessionInfo
    let createdAt: Date
}

enum Mode: Equatable {
    case approval(Approval, position: Int, total: Int)
    case question(SessionInfo)
    case working(SessionInfo, since: Date, others: Int)
    case done(SessionInfo)
    case ready(SessionInfo)
    case idle

    var key: String {
        switch self {
        case .approval(let a, _, _): return "approval:" + a.requestID
        case .question(let s): return "question:" + s.key
        case .working(let s, _, _): return "working:" + s.key
        case .done(let s): return "done:" + s.key
        case .ready(let s): return "ready:" + s.key
        case .idle: return "idle"
        }
    }

    var session: SessionInfo? {
        switch self {
        case .approval(let a, _, _): return a.session
        case .question(let s), .working(let s, _, _), .done(let s), .ready(let s): return s
        case .idle: return nil
        }
    }
}

enum ModeBuilder {
    static let doneWindow: TimeInterval = 8

    static func build(events: [BridgeEvent], codex: [CodexThread] = [], desktop: DesktopSession? = nil,
                      claudeWindow: ClaudeWindowState? = nil, desktopSince: Date? = nil, desktopDoneAt: Date? = nil,
                      answered: Set<String>, workingSince: inout [String: Date], now: Date) -> Mode {
        let resolved = Set(events.filter { $0.kind == .permissionResolved }.compactMap(\.requestID))
        var bySession: [String: [BridgeEvent]] = [:]
        for event in events { bySession[event.sessionKey, default: []].append(event) }

        var approvals: [Approval] = []
        var questions: [SessionInfo] = []
        var working: [SessionInfo] = []
        var done: [SessionInfo] = []
        var ready: [SessionInfo] = []
        var turnStart: [String: Date] = [:]

        for (key, list) in bySession {
            // Pedido continua válido enquanto só vierem notificações depois dele.
            if let index = list.lastIndex(where: { $0.kind != .notification }),
               list[index].kind == .permissionRequest {
                let request = list[index]
                if let rid = request.requestID,
                   !resolved.contains(rid), !answered.contains(rid), !Bridge.hasPendingResponse(rid),
                   (request.expiresAt ?? .distantFuture) > now {
                    approvals.append(Approval(
                        requestID: rid,
                        tool: Text.toolName(request.title),
                        detail: Text.compact(request.prompt ?? ""),
                        risky: Danger.isRisky((request.title ?? "") + " " + (request.prompt ?? "")),
                        session: SessionInfo(request),
                        createdAt: request.createdAt))
                    continue
                }
            }

            guard let last = list.last else { continue }
            let age = now.timeIntervalSince(last.createdAt)
            let info = SessionInfo(last)
            switch last.kind {
            case .permissionRequest:
                if age < 3600 { working.append(info) } // expirou/foi respondido no terminal
            case .question:
                if age < 30 * 60 { questions.append(info) }
            case .sessionStarted, .working, .permissionResolved:
                if last.title == "SessionStart" {
                    if age < 30 * 60 { ready.append(info) }
                } else if age < 3600 {
                    working.append(info)
                    let lastStop = list.lastIndex(where: { $0.kind == .completed }) ?? -1
                    let turn = list.suffix(from: lastStop + 1).first(where: { $0.title == "UserPromptSubmit" })
                    turnStart[key] = turn?.createdAt ?? last.createdAt
                }
            case .completed:
                if age < doneWindow { done.append(info) }
            case .notification:
                if age < 30 * 60 { ready.append(info) }
            }
        }

        // Codex: o registro de sessão dele é mais fiel pra trabalhando/pronto do que os hooks.
        for thread in codex {
            let key = "codex." + thread.id
            guard thread.state != .idle else { continue }
            working.removeAll { $0.key == key }
            done.removeAll { $0.key == key }
            ready.removeAll { $0.key == key }
            let info = SessionInfo(
                key: key, provider: "codex", project: thread.project, detail: nil,
                updatedAt: thread.updatedAt, terminal: "com.openai.codex", threadID: thread.id)
            if thread.state == .working {
                working.append(info)
                turnStart[key] = thread.turnStart ?? thread.updatedAt
            } else if thread.state == .done {
                done.append(info)
            }
        }

        // Claude Desktop (conversas do app): janela lida pela Acessibilidade (gerando / pedido de permissão)
        // + ferramentas no log do Desktop Commander. Chamada do Codex no mesmo MCP é descontada.
        let desktopKey = "claude.desktop"
        let codexOwnsDC = codex.contains(where: { thread in
            guard thread.state == .working, let activity = thread.activity, let desktop else { return false }
            return activity.label.hasPrefix(t("Usando ", "Using ") + "desktop") && abs(activity.at.timeIntervalSince(desktop.lastAt)) < 5
        })
        let dcWorking = (desktop?.isWorking(now: now) ?? false) && !codexOwnsDC
            && !working.contains(where: { $0.provider == "claude" })
        let generating = claudeWindow?.generating ?? false
        func desktopInfo(_ detail: String?, _ updated: Date) -> SessionInfo {
            SessionInfo(key: desktopKey, provider: "claude", project: "Desktop", detail: detail, updatedAt: updated,
                        terminal: ClaudeWindow.bundleID, threadID: nil)
        }
        if claudeWindow?.needsPermission == true {
            questions.append(desktopInfo(t("Pedido de permissão no Claude, toque pra abrir", "Claude is asking for permission, tap to open"), now))
        } else if generating || dcWorking {
            working.append(desktopInfo(nil, generating ? now : (desktop?.lastAt ?? now)))
            turnStart[desktopKey] = desktopSince ?? desktop?.burstStart ?? now
        } else if let doneAt = desktopDoneAt, now.timeIntervalSince(doneAt) < doneWindow {
            done.append(desktopInfo(nil, doneAt))
        }

        let workingKeys = Set(working.map(\.key))
        workingSince = workingSince.filter { workingKeys.contains($0.key) }
        for s in working where workingSince[s.key] == nil {
            workingSince[s.key] = turnStart[s.key] ?? s.updatedAt
        }

        if !approvals.isEmpty {
            let sorted = approvals.sorted { $0.createdAt < $1.createdAt }
            return .approval(sorted[0], position: 1, total: sorted.count)
        }
        if let q = questions.max(by: { $0.updatedAt < $1.updatedAt }) { return .question(q) }
        if let w = working.max(by: { $0.updatedAt < $1.updatedAt }) {
            return .working(w, since: workingSince[w.key] ?? w.updatedAt, others: working.count - 1)
        }
        if let d = done.max(by: { $0.updatedAt < $1.updatedAt }) { return .done(d) }
        if let r = ready.max(by: { $0.updatedAt < $1.updatedAt }) { return .ready(r) }
        return .idle
    }
}
