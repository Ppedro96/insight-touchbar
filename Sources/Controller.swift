import AppKit
import Darwin

@MainActor
final class TouchBarController: NSObject, NSTouchBarDelegate {
    static let shared = TouchBarController()

    static let trayID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.tray")
    static let statusID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.status")
    static let denyID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.deny")
    static let allowID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.allow")
    static let openID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.open")
    static let usageID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.usage")

    private let bar = NSTouchBar()
    private let mascot = MascotView()
    private var codexThreads: [CodexThread] = []
    private var trayItem: NSCustomTouchBarItem?
    private let trayButton = NSButton(title: "", target: nil, action: nil)

    private let statusStack = NSStackView()
    private let statusTitle = label(14, weight: .semibold)
    private let statusDetail = label(13, color: .secondaryLabelColor)
    private let denyButton = NSButton(title: t("Negar", "Deny"), target: nil, action: nil)
    private let allowButton = NSButton(title: t("Permitir", "Allow"), target: nil, action: nil)
    private let openButton = NSButton(title: t("Abrir", "Open"), target: nil, action: nil)
    private let usageStrip = UsageStripView()
    private var detailWidth: NSLayoutConstraint?
    private var trayKey = ""
    private var trayOnlyUntil: Date?

    private var events: [BridgeEvent] = []
    private var mode: Mode = .idle
    private var presentedKey: String?
    private var answered: Set<String> = []
    private var workingSince: [String: Date] = [:]
    private var usage: UsageSnapshot?
    private var codexUsage: UsageSnapshot?
    private var antigravityUsage: UsageSnapshot?
    private var desktop: DesktopSession?
    private var claudeWindow: ClaudeWindowState?
    private var desktopSince: Date?
    private var desktopDoneAt: Date?

    static let newID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.new")
    static let printID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.print")
    static let promptsID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.prompts")
    static let sessionsID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.sessions")
    static let backID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.back")
    static let miniID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.mini")
    static let stackID = NSTouchBarItem.Identifier("marketing.insight360.touchbar.stack")
    static func promptID(_ i: Int) -> NSTouchBarItem.Identifier { .init("marketing.insight360.touchbar.prompt.\(i)") }
    static func sessionItemID(_ i: Int) -> NSTouchBarItem.Identifier { .init("marketing.insight360.touchbar.session.\(i)") }

    private enum Page { case main, actions, prompts, sessions }
    private var page: Page = .main
    private var pageUntil: Date?
    private var promptList: [SavedPrompt] = []
    private var sessionActions: [() -> Void] = []
    private let miniUsage = MiniUsageView()
    private let stackUsage = NSImageView()
    private lazy var newButton = actionButton(t("Nova", "New"), "square.and.pencil", #selector(newTapped))
    private lazy var printButton = actionButton(t("Print", "Screenshot"), "camera.viewfinder", #selector(printTapped))
    private lazy var promptsButton = actionButton("Prompts", "text.bubble", #selector(promptsTapped))
    private lazy var sessionsButton = actionButton(t("Sessões", "Sessions"), "rectangle.stack", #selector(sessionsTapped))
    private lazy var backButton = actionButton("", "chevron.left", #selector(backTapped))
    private lazy var promptButtons: [NSButton] = (0..<6).map { i in
        let button = NSButton(title: "", target: self, action: #selector(promptTapped(_:)))
        button.tag = i
        return button
    }
    private lazy var sessionButtons: [NSButton] = (0..<4).map { i in
        let button = NSButton(title: "", target: self, action: #selector(sessionTapped(_:)))
        button.tag = i
        button.imagePosition = .imageLeading
        return button
    }
    private var armedAt = Date.distantPast
    private var confirmUntil: Date?
    private var watcher: DispatchSourceFileSystemObject?
    private var timers: [Timer] = []
    private var refreshQueued = false
    private var loading = false
    private var reloadAgain = false

    private var placement: Int64 {
        Int64(UserDefaults.standard.object(forKey: "placement") as? Int ?? 0)
    }

    func start() {
        guard DFR.isAvailable else {
            NSLog("InsightTouchBar: API da Touch Bar indisponível neste Mac")
            return
        }
        configureViews()
        bar.delegate = self
        bar.defaultItemIdentifiers = [Self.usageID]

        let tray = NSCustomTouchBarItem(identifier: Self.trayID)
        tray.view = trayButton
        trayItem = tray
        DFR.showsCloseBoxWhenFrontMost(true)
        DFR.addSystemTrayItem(tray)
        DFR.setControlStripPresence(Self.trayID, true)

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontAppChanged),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(macWoke), name: NSWorkspace.didWakeNotification, object: nil)

        startWatcher()
        Bridge.writeHeartbeat()
        usage = ClaudeUsage.read()
        loadEvents()

        NotificationCenter.default.addObserver(
            self, selector: #selector(frontAppChanged),
            name: TouchBarOwnership.didLearnApp, object: nil)

        schedule(2) { _ in Bridge.writeHeartbeat() }
        schedule(5) { $0.loadEvents() }
        schedule(2) { $0.pollCodexIfActive() }
        schedule(1.5) { $0.pollDesktop() }
        schedule(2) { $0.pollClaudeWindow() }
        schedule(300) { $0.refreshCodexLive(); $0.refreshAntigravity() }
        refreshCodexLive()
        refreshAntigravity()
        ClaudeWindow.requestTrustOnce()
        // Gatilho interno (teste/atalhos): abre "actions", "prompts", "sessions" ou "tray" sem tocar na Touch Bar.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("marketing.insight360.touchbar.page"), object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                let controller = TouchBarController.shared
                switch note.object as? String {
                case "tray": // mostra só a Control Strip por 5s, pra conferir o mostrador
                    controller.trayOnlyUntil = Date().addingTimeInterval(5)
                    DFR.minimize(controller.bar)
                    controller.presentedKey = nil
                    return
                case "actions": controller.actionsTapped()
                case "prompts": controller.promptsTapped()
                case "sessions": controller.sessionsTapped()
                default: controller.backTapped()
                }
                controller.updatePresentation(force: true)
            }
        }
        schedule(1) { $0.tick() }
        schedule(0.125) { $0.animate() }
        schedule(30) { $0.usage = ClaudeUsage.read(); $0.render() }
        schedule(3600) { _ in ClaudeActivity.prune() }
        ClaudeActivity.prune()
        NSLog("InsightTouchBar: iniciado (placement \(placement))")
    }

    func stop() {
        timers.forEach { $0.invalidate() }
        watcher?.cancel()
        DFR.dismiss(bar)
        DFR.setControlStripPresence(Self.trayID, false)
        if let trayItem { DFR.removeSystemTrayItem(trayItem) }
    }

    // MARK: Ciclo

    private func schedule(_ interval: TimeInterval, _ body: @escaping (TouchBarController) -> Void) {
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                body(self)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    private func startWatcher() {
        try? FileManager.default.createDirectory(at: Paths.events, withIntermediateDirectories: true)
        let fd = open(Paths.events.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.queueReload() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }

    private func queueReload() {
        guard !refreshQueued else { return }
        refreshQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshQueued = false
                self?.loadEvents()
            }
        }
    }

    private func loadEvents() {
        guard !loading else { reloadAgain = true; return }
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let fresh = Bridge.recentEvents()
            let codex = CodexReader.recent()
            let codexUsage = CodexUsage.read()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let controller = TouchBarController.shared
                    controller.loading = false
                    controller.events = fresh
                    controller.codexThreads = codex
                    controller.codexUsage = codexUsage
                    controller.recompute()
                    if controller.reloadAgain {
                        controller.reloadAgain = false
                        controller.loadEvents()
                    }
                }
            }
        }
    }

    private func tick() {
        if let until = confirmUntil, until <= Date() { confirmUntil = nil }
        if let until = pageUntil, until <= Date() { page = .main; pageUntil = nil; render() }
        switch mode {
        case .working, .done, .approval: recompute() // cronômetro, expiração do "Pronto" e do pedido
        case .question, .ready, .idle: break
        }
    }

    /// Mascote só anima quando está na tela e tem motivo (trabalhando, pedido, pronto, piscada no "pronto").
    private func animate() {
        guard presentedKey != nil, !mascot.isHidden else { return }
        switch mascot.mood {
        case .working, .attention, .done: mascot.step()
        case .idle: mascot.idleStep()
        }
    }

    private static let desktopQueue = DispatchQueue(label: "marketing.insight360.touchbar.desktop")

    private func pollDesktop() {
        Self.desktopQueue.async {
            let session = DesktopActivity.poll()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let controller = TouchBarController.shared
                    guard controller.desktop != session else { return }
                    controller.desktop = session
                    controller.recompute()
                }
            }
        }
    }

    private func pollClaudeWindow() {
        Self.desktopQueue.async {
            let state = ClaudeWindow.poll()
            let trusted = ClaudeWindow.isTrusted
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let controller = TouchBarController.shared
                    if trusted != controller.trusted {
                        controller.trusted = trusted
                        NSLog("InsightTouchBar: Acessibilidade \(trusted ? "liberada" : "pendente (Ajustes > Privacidade e Segurança > Acessibilidade)")")
                    }
                    let was = controller.claudeWindow?.generating ?? false
                    let now = state?.generating ?? false
                    if now && !was { controller.desktopSince = Date(); controller.desktopDoneAt = nil }
                    if !now && was { controller.desktopDoneAt = Date(); controller.desktopSince = nil }
                    guard controller.claudeWindow != state else { return }
                    controller.claudeWindow = state
                    controller.recompute()
                }
            }
        }
    }

    private var trusted: Bool?
    private var failures: [String: String] = [:]

    private func refreshCodexLive(retry: Bool = true) {
        DispatchQueue.global(qos: .utility).async {
            let result = CodexUsage.refreshLive()
            let usage = CodexUsage.read()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let controller = TouchBarController.shared
                    controller.codexUsage = usage
                    controller.note(result, "Codex", retry: retry) { $0.refreshCodexLive(retry: false) }
                }
            }
        }
    }

    private func refreshAntigravity(retry: Bool = true) {
        guard AntigravityUsage.isConfigured else { antigravityUsage = nil; return }
        DispatchQueue.global(qos: .utility).async {
            let result = AntigravityUsage.refresh()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let controller = TouchBarController.shared
                    if case .success(let usage) = result { controller.antigravityUsage = usage } // falhou: fica a última, que envelhece
                    controller.note(result, "Antigravity", retry: retry) { $0.refreshAntigravity(retry: false) }
                }
            }
        }
    }

    /// Falha de leitura vai pro log uma vez por motivo e ganha uma nova tentativa em 1 min.
    private func note(_ result: Result<UsageSnapshot, UsageFailure>, _ name: String, retry: Bool,
                      again: @escaping (TouchBarController) -> Void) {
        switch result {
        case .success:
            if failures.removeValue(forKey: name) != nil { NSLog("InsightTouchBar: uso do \(name) voltou a ser lido") }
        case .failure(let failure):
            if failures[name] != failure.reason { NSLog("InsightTouchBar: uso do \(name) sem leitura: \(failure.reason)") }
            failures[name] = failure.reason
            if retry {
                DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
                    MainActor.assumeIsolated { if let self { again(self) } }
                }
            }
        }
        render()
    }

    private var providers: [ProviderUsage] {
        var list = [ProviderUsage(kind: .claude, name: "Claude", usage: usage),
                    ProviderUsage(kind: .codex, name: "Codex", usage: codexUsage)]
        if AntigravityUsage.isConfigured {
            list.append(ProviderUsage(kind: .antigravity, name: "Antigravity", usage: antigravityUsage?.effective()))
        }
        return list
    }

    @objc private func macWoke() {
        usage = ClaudeUsage.read()
        refreshCodexLive()
        refreshAntigravity()
    }

    private func pollCodexIfActive() {
        if case .working(let s, _, _) = mode, s.provider == "codex" { loadEvents() }
        else if codexThreads.contains(where: { $0.state != .idle }) { loadEvents() }
    }

    private func recompute() {
        let next = ModeBuilder.build(events: events, codex: codexThreads, desktop: desktop,
                                     claudeWindow: claudeWindow, desktopSince: desktopSince, desktopDoneAt: desktopDoneAt,
                                     answered: answered, workingSince: &workingSince, now: Date())
        if next.key != mode.key {
            confirmUntil = nil
            if case .approval = next { armedAt = Date().addingTimeInterval(0.7) }
        }
        mode = next
        render()
        updatePresentation(force: false)
    }

    @objc private func frontAppChanged() {
        render()
        updatePresentation(force: false)
    }

    /// Claude ou Codex em foco → mostra os botões de ação.
    private var chatAppInFront: String? {
        guard let bid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return nil }
        return [ClaudeWindow.bundleID, "com.openai.codex"].contains(bid) ? bid : nil
    }

    /// IAs e apps sem Touch Bar própria recebem a nossa; app com Touch Bar personalizada fica com a dele.
    private var frontmostWantsOurBar: Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return true }
        if let bid = app.bundleIdentifier, bid == mode.session?.terminal { return true }
        return !TouchBarOwnership.hasOwnTouchBar(app)
    }

    private func shouldAutoPresent() -> Bool {
        switch mode {
        case .approval, .question: return true
        case .working, .done, .ready, .idle: return frontmostWantsOurBar
        }
    }

    private func updatePresentation(force: Bool) {
        if let until = trayOnlyUntil, until > Date() { return }
        trayOnlyUntil = nil
        if force || shouldAutoPresent() {
            if force || presentedKey != mode.key {
                DFR.present(bar, placement: placement, trayID: Self.trayID)
                presentedKey = mode.key
            }
        } else if presentedKey != nil {
            DFR.minimize(bar)
            presentedKey = nil
        }
    }

    // MARK: Render

    private func configureViews() {
        statusStack.orientation = .horizontal
        statusStack.alignment = .centerY
        statusStack.spacing = 6
        [mascot, statusTitle, statusDetail].forEach { statusStack.addArrangedSubview($0) }
        statusStack.setCustomSpacing(4, after: mascot)
        let tap = NSClickGestureRecognizer(target: self, action: #selector(openTapped))
        tap.allowedTouchTypes = .direct
        statusStack.addGestureRecognizer(tap)
        let usageTap = NSClickGestureRecognizer(target: self, action: #selector(actionsTapped))
        usageTap.allowedTouchTypes = .direct
        usageStrip.addGestureRecognizer(usageTap)
        let miniTap = NSClickGestureRecognizer(target: self, action: #selector(actionsTapped))
        miniTap.allowedTouchTypes = .direct
        miniUsage.addGestureRecognizer(miniTap)
        statusDetail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let width = statusDetail.widthAnchor.constraint(equalToConstant: 200)
        width.isActive = true
        detailWidth = width

        denyButton.target = self
        denyButton.action = #selector(denyTapped)
        denyButton.bezelColor = NSColor.systemRed.withAlphaComponent(0.85)
        allowButton.target = self
        allowButton.action = #selector(allowTapped)
        allowButton.bezelColor = NSColor.systemGreen.withAlphaComponent(0.85)
        openButton.target = self
        openButton.action = #selector(openTapped)
        openButton.image = NSImage(systemSymbolName: "arrow.up.forward.app", accessibilityDescription: nil)
        openButton.imagePosition = .imageLeading

        trayButton.target = self
        trayButton.action = #selector(trayTapped)
    }

    // A Touch Bar reserva a largura natural do texto mesmo truncado; por isso a largura é fixada aqui.
    private func setStatus(_ title: String, _ detail: String, mono: Bool = false, maxDetail: CGFloat = 165) {
        statusTitle.stringValue = title
        statusDetail.stringValue = detail
        statusDetail.font = mono ? .monospacedSystemFont(ofSize: 12, weight: .regular) : .systemFont(ofSize: 13)
        let natural = ceil(NSAttributedString(string: detail, attributes: [.font: statusDetail.font as Any]).size().width) + 10
        detailWidth?.constant = min(natural, maxDetail)
    }

    private func setIdentifiers(_ ids: [NSTouchBarItem.Identifier]) {
        if bar.defaultItemIdentifiers != ids { bar.defaultItemIdentifiers = ids }
    }

    private func where_(_ s: SessionInfo) -> String {
        let provider = s.provider == "codex" ? "Codex" : (s.provider == "opencode" ? "OpenCode" : "Claude")
        return [provider, s.project].compactMap { $0 }.joined(separator: " · ")
    }

    private func mascotKind(_ s: SessionInfo?) -> MascotKind { s?.provider == "codex" ? .codex : .claude }

    /// Ferramenta em uso agora (Claude pelo hook de atividade, Codex pelo registro de sessão).
    private func currentActivity(_ s: SessionInfo, now: Date) -> String? {
        let activity: Activity?
        if s.key == "claude.desktop" {
            activity = desktop?.activity
        } else if s.provider == "codex" {
            activity = codexThreads.first(where: { "codex." + $0.id == s.key })?.activity
        } else {
            activity = ClaudeActivity.read(sessionID: s.sessionID)
        }
        guard let activity, activity.isTool, now.timeIntervalSince(activity.at) < 90 else { return nil }
        return activity.label
    }

    private func render() {
        let now = Date()
        mascot.kind = mascotKind(mode.session)
        switch mode {
        case .approval, .question: mascot.mood = .attention
        case .working: mascot.mood = .working
        case .done: mascot.mood = .done
        case .ready, .idle: mascot.mood = .idle
        }
        // O uso aparece sempre: na barra (inteiro ou compacto) e no mostrador da Control Strip.
        let providers = self.providers
        miniUsage.update(providers)
        updateTray(providers)
        if case .approval = mode { page = .main }
        if case .question = mode { page = .main }
        switch page {
        case .actions:
            setIdentifiers([Self.backID, Self.newID, Self.printID, Self.promptsID, Self.sessionsID, .flexibleSpace, Self.stackID])
            return
        case .prompts: renderPrompts(); return
        case .sessions: renderSessions(); return
        case .main: break
        }
        switch mode {
        case .approval(let a, let position, let total):
            let counter = total > 1 ? " \(position)/\(total)" : ""
            setStatus(t("Precisa de você", "Needs you") + counter,
                      "\(a.tool): \(a.detail.isEmpty ? where_(a.session) : a.detail)", mono: true, maxDetail: 220)
            let confirming = confirmUntil.map { $0 > now } ?? false
            allowButton.title = confirming ? t("Confirmar?", "Confirm?") : t("Permitir", "Allow") + (a.risky ? " ⚠︎" : "")
            allowButton.bezelColor = (confirming ? NSColor.systemOrange : NSColor.systemGreen).withAlphaComponent(0.85)
            // "Abrir" não cabe aqui: tocar no texto abre a conversa.
            setIdentifiers([Self.statusID, .flexibleSpace, Self.stackID, Self.denyID, Self.allowID])
        case .question(let s):
            setStatus(s.key == "claude.desktop" ? t("Precisa de você", "Needs you") : t("Pergunta pra você", "Question for you"),
                      s.detail ?? where_(s))
            setIdentifiers([Self.statusID, .flexibleSpace, Self.miniID, Self.openID])
        case .working(let s, let since, let others):
            // Verbo que troca a cada 4s + reticências, e à direita o que está fazendo · tempo.
            let verbs = ActivityLabel.thinking
            let verb = verbs[Int(now.timeIntervalSince(since) / 4) % verbs.count]
            let dots = String(repeating: ".", count: Int(now.timeIntervalSince1970) % 3 + 1)
            let extra = others > 0 ? "  +\(others)" : ""
            let doing = currentActivity(s, now: now) ?? where_(s)
            // Sobra pro texto o que o título e os limites não ocupam (com dois provedores, mais).
            let titleWidth = NSAttributedString(string: verb + "..." + extra, attributes: [.font: statusTitle.font as Any]).size().width
            setStatus(verb + dots + extra, "\(doing) · \(Text.elapsed(since: since, now: now))",
                      maxDetail: max(120, 465 - miniUsage.fittingSize.width - titleWidth))
            // reticências invisíveis completam até 3 pra o texto não "pular" a cada segundo
            let title = NSMutableAttributedString(string: verb + dots, attributes: [.font: statusTitle.font as Any, .foregroundColor: NSColor.labelColor])
            title.append(NSAttributedString(string: String(repeating: ".", count: 3 - dots.count), attributes: [.font: statusTitle.font as Any, .foregroundColor: NSColor.clear]))
            title.append(NSAttributedString(string: extra, attributes: [.font: statusTitle.font as Any, .foregroundColor: NSColor.secondaryLabelColor]))
            statusTitle.attributedStringValue = title
            setIdentifiers([Self.statusID, .flexibleSpace, Self.miniID, Self.openID])
        case .done(let s):
            setStatus(t("Pronto", "Done"), where_(s))
            setIdentifiers([Self.statusID, .flexibleSpace, Self.miniID, Self.openID])
        case .ready:
            setStatus(t("Pronto", "Ready"), "", maxDetail: 0)
            usageStrip.update(providers)
            setIdentifiers([Self.statusID, .flexibleSpace, Self.usageID])
        case .idle:
            usageStrip.update(providers)
            setIdentifiers([Self.usageID])
        }
    }

    private func renderPrompts() {
        promptList = Actions.prompts()
        let count = min(promptList.count, promptButtons.count)
        for i in 0..<count { promptButtons[i].title = promptList[i].title }
        setIdentifiers([Self.backID] + (0..<count).map(Self.promptID))
    }

    /// Conversas pra abrir direto: Claude Desktop + conversas recentes do Codex.
    private func renderSessions() {
        var entries: [(title: String, icon: String, color: NSColor, open: () -> Void)] = []
        if NSRunningApplication.runningApplications(withBundleIdentifier: ClaudeWindow.bundleID).first != nil {
            let state = claudeWindow?.generating == true ? t("Claude · gerando", "Claude · writing") : "Claude Desktop"
            entries.append((state, "sparkles", NSColor(red: 0.88, green: 0.48, blue: 0.32, alpha: 1),
                            { Actions.activate(ClaudeWindow.bundleID) }))
        }
        for thread in CodexReader.recentSummaries(limit: 4) {
            let id = thread.id
            entries.append((thread.title, "terminal", NSColor(red: 0.37, green: 0.92, blue: 0.83, alpha: 1), {
                if let url = URL(string: "codex://threads/\(id)") { NSWorkspace.shared.open(url) }
            }))
        }
        let shown = Array(entries.prefix(sessionButtons.count))
        sessionActions = shown.map(\.open)
        for (i, entry) in shown.enumerated() {
            let title = entry.title.count > 16 ? String(entry.title.prefix(15)) + "…" : entry.title
            sessionButtons[i].title = title
            sessionButtons[i].image = symbol(entry.icon, entry.color, size: 13)
        }
        setIdentifiers([Self.backID] + (0..<shown.count).map(Self.sessionItemID))
    }

    private func actionButton(_ title: String, _ icon: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.image = symbol(icon, .white, size: 14)
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        return button
    }

    @objc private func newTapped() { Actions.newConversation(in: chatAppInFront ?? ClaudeWindow.bundleID) }
    @objc private func printTapped() { Actions.printToChat(in: chatAppInFront ?? ClaudeWindow.bundleID) }
    /// Ações só sob demanda: toque na faixa de uso.
    @objc private func actionsTapped() { page = .actions; pageUntil = Date().addingTimeInterval(15); render() }
    @objc private func promptsTapped() { page = .prompts; pageUntil = Date().addingTimeInterval(15); render() }
    @objc private func sessionsTapped() { page = .sessions; pageUntil = Date().addingTimeInterval(15); render() }
    @objc private func backTapped() { page = .main; pageUntil = nil; render() }

    @objc private func promptTapped(_ sender: NSButton) {
        guard promptList.indices.contains(sender.tag) else { return }
        Actions.insert(promptList[sender.tag], in: chatAppInFront ?? ClaudeWindow.bundleID)
        backTapped()
    }

    @objc private func sessionTapped(_ sender: NSButton) {
        guard sessionActions.indices.contains(sender.tag) else { return }
        sessionActions[sender.tag]()
        backTapped()
    }

    /// Mostrador da Control Strip: cada provedor com o mascote dele. Só redesenha quando o número muda.
    private func updateTray(_ providers: [ProviderUsage]) {
        let key = providers.map { UsageBadge.text($0.usage).0 }.joined(separator: "|")
        guard key != trayKey else { return }
        trayKey = key
        trayButton.title = ""
        trayButton.imagePosition = .imageOnly
        trayButton.image = TrayArt.image(providers)
        stackUsage.image = trayButton.image
    }

    // MARK: Ações

    @objc private func allowTapped() { decide(allow: true) }
    @objc private func denyTapped() { decide(allow: false) }

    private func decide(allow: Bool) {
        guard case .approval(let approval, _, _) = mode else { return }
        let now = Date()
        guard now >= armedAt else { return } // ignora toque acidental logo que aparece
        if allow && approval.risky && !(confirmUntil.map { $0 > now } ?? false) {
            confirmUntil = now.addingTimeInterval(3)
            render()
            return
        }
        do {
            try Bridge.respond(approval.requestID, allow: allow)
            answered.insert(approval.requestID)
            confirmUntil = nil
            NSLog("InsightTouchBar: \(allow ? "permitido" : "negado") \(approval.requestID)")
            recompute()
        } catch {
            statusTitle.stringValue = t("Falhou ao responder", "Could not answer")
            NSLog("InsightTouchBar: falha ao responder \(error)")
        }
    }

    @objc private func openTapped() {
        guard let s = mode.session else { return }
        if s.provider == "codex", let thread = s.threadID,
           let encoded = thread.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-"))),
           let url = URL(string: "codex://threads/\(encoded)"), NSWorkspace.shared.open(url) {
            return
        }
        let bid = s.terminal ?? (s.provider == "codex" ? "com.openai.codex" : "com.apple.Terminal")
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first {
            running.activate(options: [.activateAllWindows])
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    @objc private func trayTapped() {
        render()
        updatePresentation(force: true)
    }

    // MARK: NSTouchBarDelegate

    nonisolated func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        MainActor.assumeIsolated {
            let item = NSCustomTouchBarItem(identifier: identifier)
            switch identifier {
            case Self.statusID: item.view = statusStack
            case Self.denyID: item.view = denyButton
            case Self.allowID: item.view = allowButton
            case Self.openID: item.view = openButton
            case Self.usageID: item.view = usageStrip
            case Self.newID: item.view = newButton
            case Self.printID: item.view = printButton
            case Self.promptsID: item.view = promptsButton
            case Self.sessionsID: item.view = sessionsButton
            case Self.backID: item.view = backButton
            case Self.miniID: item.view = miniUsage
            case Self.stackID: item.view = stackUsage
            default:
                let raw = identifier.rawValue
                let index = Int(raw.split(separator: ".").last ?? "") ?? -1
                if raw.hasPrefix("marketing.insight360.touchbar.prompt."), promptButtons.indices.contains(index) {
                    item.view = promptButtons[index]
                } else if raw.hasPrefix("marketing.insight360.touchbar.session."), sessionButtons.indices.contains(index) {
                    item.view = sessionButtons[index]
                } else {
                    return nil
                }
            }
            return item
        }
    }
}
