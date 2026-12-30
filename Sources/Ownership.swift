// Quem fica com a Touch Bar quando o agente está trabalhando/ocioso:
// - IAs (Claude, Codex, terminais, editores com agente) → a nossa
// - App com Touch Bar personalizada (Finder, navegadores, Adobe, Office, apps da Apple…) → a dele
// - App sem nada lá → a nossa
// Pedido de aprovação aparece sempre, em qualquer app.
// Ajuste manual: defaults write marketing.insight360.touchbar ownBar.<bundleID> -bool YES|NO

import AppKit

@MainActor
enum TouchBarOwnership {
    static let didLearnApp = Notification.Name("InsightTouchBarDidLearnApp")

    static let agentApps: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.microsoft.VSCode", "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty", "com.openai.codex", "com.anthropic.claudefordesktop",
        "com.todesktop.230313mzl4w4u92", "ai.opencode.desktop", "dev.zed.Zed", "com.exafunction.windsurf",
        "com.openai.chat",
    ]

    /// Prefixo terminado em "." vale pra família inteira (ex.: todos os apps Adobe).
    static let knownCustom: [String] = [
        "com.apple.finder", "com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac",
        "com.brave.Browser", "company.thebrowser.Browser", "org.mozilla.firefox", "com.operasoftware.Opera",
        "com.adobe.", "com.apple.FinalCut", "com.apple.motionapp", "com.apple.compressor",
        "com.apple.mail", "com.apple.Notes", "com.apple.iWork.", "com.apple.Photos", "com.apple.Music",
        "com.apple.QuickTimePlayerX", "com.apple.dt.Xcode", "com.apple.iCal", "com.apple.MobileSMS",
        "com.apple.TextEdit", "com.apple.Preview", "com.apple.Maps", "com.apple.reminders",
        "com.apple.TV", "com.apple.podcasts", "com.apple.FaceTime", "com.apple.Safari.WebApp",
        "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint", "com.microsoft.Outlook",
        "com.apple.garageband10", "com.apple.logic10", "com.blackmagic-design.DaVinciResolve",
    ]

    private static let cacheKey = "ownTouchBarCache"
    private static var learned: [String: Bool] =
        (UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: Bool]) ?? [:]
    private static var scanning = Set<String>()

    static func hasOwnTouchBar(_ app: NSRunningApplication) -> Bool {
        guard let bid = app.bundleIdentifier else { return false }
        if agentApps.contains(bid) { return false }
        if let manual = UserDefaults.standard.object(forKey: "ownBar." + bid) as? Bool { return manual }
        if knownCustom.contains(where: { bid == $0 || ($0.hasSuffix(".") && bid.hasPrefix($0)) }) { return true }
        if let known = learned[bid] { return known }
        scan(bid: bid, executable: app.executableURL)
        return true // enquanto não sabe, não invade a Touch Bar do app
    }

    /// App nativo que monta Touch Bar própria referencia NSTouchBar no executável principal.
    /// Electron/CEF deixam isso no framework e normalmente não mostram nada → fica a nossa.
    private static func scan(bid: String, executable: URL?) {
        guard !scanning.contains(bid) else { return }
        scanning.insert(bid)
        DispatchQueue.global(qos: .utility).async {
            var found = true
            if let executable, let data = try? Data(contentsOf: executable, options: .alwaysMapped) {
                found = data.range(of: Data("NSTouchBar".utf8)) != nil
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    scanning.remove(bid)
                    learned[bid] = found
                    UserDefaults.standard.set(learned, forKey: cacheKey)
                    NSLog("InsightTouchBar: \(bid) \(found ? "tem Touch Bar própria" : "sem Touch Bar própria → usa a nossa")")
                    NotificationCenter.default.post(name: didLearnApp, object: nil)
                }
            }
        }
    }
}
