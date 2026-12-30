// Ícone oficial do app de cada provedor, lido na hora do que está instalado no Mac.
// Nenhum ícone de terceiro vem neste repositório: sem o app instalado, aparece o mascote.

import AppKit

enum AppIcon {
    /// Quem aparece com o ícone do app nos limites. Padrão: todos. O mascote animado é só pra quando o agente trabalha.
    /// defaults write marketing.insight360.touchbar appIcons "claude codex"  (ou "none", pra ver os mascotes também aqui)
    static var enabled: Set<MascotKind> = {
        let names = (UserDefaults.standard.string(forKey: "appIcons") ?? "claude codex antigravity").components(separatedBy: " ")
        return Set(MascotKind.allCases.filter { names.contains($0.rawValue) })
    }()

    private static let bundles: [MascotKind: String] = [
        .claude: "com.anthropic.claudefordesktop", .codex: "com.openai.codex", .antigravity: "com.google.antigravity",
    ]
    private static var cache: [MascotKind: NSImage] = [:]

    static func image(_ kind: MascotKind) -> NSImage? {
        guard enabled.contains(kind) else { return nil }
        if let cached = cache[kind] { return cached }
        guard let bundle = bundles[kind], let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[kind] = icon
        return icon
    }

    static func draw(_ icon: NSImage, side: CGFloat, center: NSPoint) {
        NSGraphicsContext.current?.shouldAntialias = true
        NSGraphicsContext.current?.imageInterpolation = .high
        icon.draw(in: NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side),
                  from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
