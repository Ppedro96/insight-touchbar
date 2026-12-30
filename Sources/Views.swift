import AppKit

final class BarView: NSView {
    var percent: Int = 0 { didSet { needsDisplay = true } }
    var stale = false { didSet { needsDisplay = true } }
    var length: CGFloat = 64 { didSet { invalidateIntrinsicContentSize() } }
    override var intrinsicContentSize: NSSize { NSSize(width: length, height: 10) }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSRect(x: 0, y: (bounds.height - 6) / 2, width: bounds.width, height: 6)
        NSColor.white.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: track, xRadius: 3, yRadius: 3).fill()
        var fill = track
        fill.size.width = track.width * CGFloat(min(100, max(0, percent))) / 100
        (stale ? NSColor.systemGray : Text.usageColor(percent)).setFill()
        NSBezierPath(roundedRect: fill, xRadius: 3, yRadius: 3).fill()
    }
}

func label(_ size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
    let field = NSTextField(labelWithString: "")
    field.font = .systemFont(ofSize: size, weight: weight)
    field.textColor = color
    field.lineBreakMode = .byTruncatingTail
    field.maximumNumberOfLines = 1
    field.cell?.truncatesLastVisibleLine = true
    return field
}

func symbol(_ name: String, _ color: NSColor, size: CGFloat = 15) -> NSImage? {
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        .applying(NSImage.SymbolConfiguration(paletteColors:
            name.hasSuffix("circle.fill") || name.hasSuffix("bubble.fill") ? [.black, color] : [color]))
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
}

/// Um provedor: mascote parado + nome + janelas 5h/semana com barra.
/// Com três na barra não cabe tudo: some o nome e a palavra "Semana", e o mascote identifica.
final class ProviderUsageView: NSStackView {
    private let mascot = MascotView(allowsAppIcon: true)
    private let title = label(13, weight: .semibold)
    private let fiveLabel = label(11, color: .secondaryLabelColor)
    private let fiveBar = BarView()
    private let fiveValue = label(12, weight: .medium)
    private let weekLabel = label(11, color: .secondaryLabelColor)
    private let weekBar = BarView()
    private let weekValue = label(12, weight: .medium)
    private let note = label(11, color: .systemOrange)
    private let tight: Bool

    init(kind: MascotKind, name: String, tight: Bool) {
        self.tight = tight
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 5
        mascot.kind = kind
        title.stringValue = name
        title.isHidden = tight
        fiveLabel.stringValue = "5h"
        weekLabel.stringValue = t("Semana", "Week")
        if tight { [fiveBar, weekBar].forEach { $0.length = 46 } }
        for view in [mascot, title, fiveLabel, fiveBar, fiveValue, weekLabel, weekBar, weekValue, note] {
            addArrangedSubview(view)
        }
        setCustomSpacing(2, after: mascot)
        setCustomSpacing(9, after: title)
        setCustomSpacing(10, after: fiveValue)
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ usage: UsageSnapshot?, now: Date = Date()) {
        guard let usage, usage.fiveHour != nil || usage.week != nil else {
            [fiveLabel, fiveBar, fiveValue, weekLabel, weekBar, weekValue].forEach { $0.isHidden = true }
            note.isHidden = false
            note.stringValue = t("sem leitura", "no reading")
            return
        }
        let stale = usage.isStale(now: now)
        // A janela de 5h fica escondida: defaults write marketing.insight360.touchbar show5h -bool YES liga.
        let showFive = usage.fiveHour != nil && UserDefaults.standard.bool(forKey: "show5h")
        [fiveLabel, fiveBar, fiveValue].forEach { $0.isHidden = !showFive }
        fill(fiveBar, fiveValue, usage.fiveHour, usage.fiveHourReset, stale, now)
        [weekBar, weekValue].forEach { $0.isHidden = usage.week == nil }
        weekLabel.isHidden = usage.week == nil || tight
        fill(weekBar, weekValue, usage.week, usage.weekReset, stale, now)
        note.isHidden = !stale
        note.stringValue = t("antigo", "old") + (usage.age(now: now).map { " · \($0)" } ?? "")
    }

    private func fill(_ bar: BarView, _ field: NSTextField, _ percent: Int?, _ reset: Date?, _ stale: Bool, _ now: Date) {
        guard let percent else { return }
        bar.percent = percent
        bar.stale = stale
        // Leitura velha: a idade importa mais que a renovação, e o espaço é um só.
        field.stringValue = "\(percent)%" + (stale ? "" : Text.reset(reset, now: now).map { " \($0)" } ?? "")
        field.textColor = stale ? .secondaryLabelColor : .labelColor
    }
}

/// Faixa de uso: os provedores lado a lado.
final class UsageStripView: NSStackView {
    private var items: [ProviderUsageView] = []

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 18
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ providers: [ProviderUsage]) {
        if items.count != providers.count {
            items.forEach { $0.removeFromSuperview() }
            items = providers.map { ProviderUsageView(kind: $0.kind, name: $0.name, tight: providers.count > 2) }
            items.forEach(addArrangedSubview)
        }
        for (view, provider) in zip(items, providers) { view.update(provider.usage) }
    }
}

/// Texto e cor do número compacto. Leitura velha sai cinza e com "?", nunca verde.
enum UsageBadge {
    static func text(_ usage: UsageSnapshot?, now: Date = Date()) -> (String, NSColor) {
        guard let usage, let value = usage.headline else { return ("–", .systemGray) }
        return usage.isStale(now: now) ? ("\(value)%?", .systemGray) : ("\(value)%", Text.usageColor(value))
    }
}

/// Uso compacto (mascote + %) que fica na barra enquanto o agente trabalha.
final class MiniUsageView: NSStackView {
    private var values: [NSTextField] = []

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 2
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ providers: [ProviderUsage]) {
        if values.count != providers.count {
            arrangedSubviews.forEach { $0.removeFromSuperview() }
            values = providers.map { provider in
                let mascot = MascotView(px: 1.5, allowsAppIcon: true)
                mascot.kind = provider.kind
                let value = label(13, weight: .semibold)
                for view in [mascot, value] {
                    view.setContentCompressionResistancePriority(.required, for: .horizontal)
                    addArrangedSubview(view)
                }
                setCustomSpacing(6, after: value)
                return value
            }
        }
        for (field, provider) in zip(values, providers) {
            (field.stringValue, field.textColor) = UsageBadge.text(provider.usage)
        }
    }
}

/// Mostrador da Control Strip, que tem largura fixa (55 pt). Até dois: um embaixo do outro, com o %.
/// Três: lado a lado, mascote em cima e número embaixo, sem os sinais (o cinza já diz que é antigo).
enum TrayArt {
    static func image(_ providers: [ProviderUsage], now: Date = Date()) -> NSImage {
        let badges = providers.map { UsageBadge.text($0.usage, now: now) }
        let image = providers.count > 2 ? columns(providers, badges) : rows(providers, badges)
        image.isTemplate = false
        return image
    }

    private static func text(_ badge: (String, NSColor), font: NSFont) -> NSAttributedString {
        NSAttributedString(string: badge.0, attributes: [.font: font, .foregroundColor: badge.1])
    }

    private static func rows(_ providers: [ProviderUsage], _ badges: [(String, NSColor)]) -> NSImage {
        let texts = badges.map { text($0, font: .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)) }
        let width = 16 + ceil(texts.map { $0.size().width }.max() ?? 0)
        return NSImage(size: NSSize(width: width, height: 30), flipped: true) { _ in
            for (i, provider) in providers.enumerated() {
                let top = CGFloat(i) * 15
                MascotView.drawSmall(provider.kind, px: 1, at: NSPoint(x: 0, y: top + 2))
                texts[i].draw(at: NSPoint(x: 16, y: top + (15 - ceil(texts[i].size().height)) / 2))
            }
            return true
        }
    }

    private static func columns(_ providers: [ProviderUsage], _ badges: [(String, NSColor)]) -> NSImage {
        let column: CGFloat = 17
        return NSImage(size: NSSize(width: column * CGFloat(providers.count) + 2, height: 30), flipped: true) { _ in
            for (i, provider) in providers.enumerated() {
                let number = badges[i].0.trimmingCharacters(in: CharacterSet(charactersIn: "%?"))
                let font = number.count > 2 ? NSFont.systemFont(ofSize: 11, weight: .semibold, width: .compressed)
                    : NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
                let drawn = text((number, badges[i].1), font: font)
                let left = CGFloat(i) * (column + 1)
                MascotView.drawSmall(provider.kind, px: 1, at: NSPoint(x: left + ((column - 12) / 2).rounded(), y: 2))
                drawn.draw(at: NSPoint(x: left + (column - drawn.size().width) / 2, y: 29 - ceil(drawn.size().height)))
            }
            return true
        }
    }
}
