// Mascotes originais em pixel art, desenhados em código (nada de personagem de marca).
// Claude → "Faísca": estrelinha laranja que pula e solta faíscas.
// Codex  → "Tela": terminalzinho que digita, com cursor piscando.
// Antigravity → "Disco": disco voador. Só entra nos limites, e só sem o app instalado (ver AppIcon.swift).

import AppKit

enum MascotKind: String, CaseIterable { case claude, codex, antigravity }
enum MascotMood { case idle, working, attention, done }

private enum MascotColor {
    static let body = NSColor(red: 0.88, green: 0.48, blue: 0.32, alpha: 1)
    static let highlight = NSColor(red: 1.0, green: 0.80, blue: 0.66, alpha: 1)
    static let eye = NSColor(red: 0.16, green: 0.09, blue: 0.06, alpha: 1)
    static let frame = NSColor(red: 0.66, green: 0.70, blue: 0.74, alpha: 1)
    static let stand = NSColor(red: 0.47, green: 0.51, blue: 0.56, alpha: 1)
    static let screen = NSColor(red: 0.06, green: 0.09, blue: 0.13, alpha: 1)
    static let ink = NSColor(red: 0.37, green: 0.92, blue: 0.83, alpha: 1)
    static let saucer: [Character: NSColor] = [
        "G": NSColor(red: 0.62, green: 0.86, blue: 1.0, alpha: 1), "E": NSColor(red: 0.08, green: 0.12, blue: 0.28, alpha: 1),
        "P": NSColor(red: 0.45, green: 0.50, blue: 1.0, alpha: 1), "L": NSColor(red: 1.0, green: 0.87, blue: 0.42, alpha: 1),
        "D": NSColor(red: 0.29, green: 0.30, blue: 0.72, alpha: 1), "R": NSColor(red: 0.80, green: 0.80, blue: 1.0, alpha: 0.32),
    ]
}

final class MascotView: NSView {
    var kind: MascotKind = .claude { didSet { if kind != oldValue { needsDisplay = true } } }
    var mood: MascotMood = .idle {
        didSet { if mood != oldValue { ticks = 0; needsDisplay = true } }
    }

    private var ticks = 0
    private var blinkCountdown = 24
    private var blinking = false
    /// Lado de cada pixel do desenho: 2 no estado principal, 1.5 no uso compacto.
    private let px: CGFloat
    /// Nos limites vai o ícone do app (AppIcon). No estado do agente, sempre o mascote animado.
    private let allowsAppIcon: Bool

    init(px: CGFloat = 2, allowsAppIcon: Bool = false) {
        self.px = px
        self.allowsAppIcon = allowsAppIcon
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 14 * px, height: 15 * px) }

    /// As posições foram desenhadas pra px = 2; nos outros tamanhos encaixa na grade da tela (0,5 pt).
    private func scaled(_ value: CGFloat) -> CGFloat { (value * px).rounded() / 2 }
    override var isFlipped: Bool { true }

    func step() {
        ticks &+= 1
        needsDisplay = true
    }

    /// Parado: só pisca de vez em quando (≈ a cada 3s), sem redesenhar à toa.
    func idleStep() {
        blinkCountdown -= 1
        if blinkCountdown == 0 {
            blinking = true
            needsDisplay = true
        } else if blinkCountdown < 0 {
            blinking = false
            blinkCountdown = 24
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if allowsAppIcon, let icon = AppIcon.image(kind) {
            AppIcon.draw(icon, side: bounds.width, center: NSPoint(x: bounds.midX, y: bounds.midY))
            return
        }
        NSGraphicsContext.current?.shouldAntialias = false
        switch kind {
        case .claude: drawSpark()
        case .codex: drawTerminal()
        case .antigravity: paint(Self.saucerRows, palette: MascotColor.saucer, ox: scaled(2), oy: scaled(4))
        }
    }

    private func dot(_ x: Int, _ y: Int, _ color: NSColor, ox: CGFloat, oy: CGFloat) {
        color.setFill()
        NSRect(x: ox + CGFloat(x) * px, y: oy + CGFloat(y) * px, width: px, height: px).fill()
    }

    private func paint(_ rows: [String], palette: [Character: NSColor], ox: CGFloat, oy: CGFloat) {
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() {
                if let color = palette[ch] { dot(x, y, color, ox: ox, oy: oy) }
            }
        }
    }

    // MARK: Claude — Faísca

    fileprivate static let sparkNormal = [
        ".....B.....",
        ".....B.....",
        "....BHB....",
        "...BBHBB...",
        ".BBBBBBBBB.",
        "BBBBEBEBBBB",
        ".BBBBBBBBB.",
        "...BBBBB...",
        "....BBB....",
        ".....B.....",
        ".....B.....",
    ]

    private static let sparkSquash = [
        ".....B.....",
        "....BHB....",
        "..BBBHBBB..",
        "BBBBBBBBBBB",
        "BBBBEBEBBBB",
        "..BBBBBBB..",
        "....BBB....",
        ".....B.....",
    ]

    private func drawSpark() {
        let body = MascotColor.body
        let bright = NSColor(red: 1.0, green: 0.62, blue: 0.42, alpha: 1)
        let highlight = MascotColor.highlight
        let eye = MascotColor.eye
        let spark = NSColor(red: 1.0, green: 0.85, blue: 0.55, alpha: 1)

        var ox = scaled(3)
        var oy = scaled(6)
        var rows = Self.sparkNormal
        var bodyColor = body
        var eyeColor = eye

        switch mood {
        case .idle:
            if blinking { eyeColor = body }
        case .working:
            let hop: [CGFloat] = [0, -1, -2, -3, -3, -2, -1, 0]
            let f = ticks % 8
            oy += hop[f] * px
            if f == 7 { rows = Self.sparkSquash; oy += 3 * px }
            // faíscas girando em volta
            let orbit: [(Int, Int)] = [(-1, 1), (11, 2), (12, 7), (-2, 8), (5, -1), (10, 10)]
            for i in 0..<2 {
                let p = orbit[(ticks / 2 + i * 3) % orbit.count]
                dot(p.0, p.1, spark, ox: ox, oy: oy - hop[f] * px)
            }
        case .attention:
            let wobble: [CGFloat] = [0, 1, 0, -1]
            ox += wobble[ticks % 4] * px
            if ticks % 4 < 2 { bodyColor = bright }
        case .done:
            let hop: [CGFloat] = [0, -2, -3, -3, -2, 0, 0, 0]
            oy += hop[ticks % 8] * px
            let confetti: [(Int, Int, NSColor)] = [
                (-1, 0, .systemPink), (11, 1, .systemYellow), (12, 6, .systemGreen),
                (-2, 6, .systemTeal), (4, -2, .systemPurple), (9, -1, .systemOrange),
            ]
            for (i, c) in confetti.enumerated() where (ticks + i) % 3 != 0 {
                dot(c.0, c.1 + (ticks % 4), c.2, ox: ox, oy: oy - hop[ticks % 8] * px)
            }
        }

        paint(rows, palette: ["B": bodyColor, "H": highlight, "E": eyeColor], ox: ox, oy: oy)
    }

    // MARK: Antigravity — Disco

    fileprivate static let saucerRows = [
        "....GGGG....",
        "...GGGGGG...",
        "...GEGGEG...",
        ".PPPPPPPPPP.",
        "PLPPLPPLPPLP",
        ".DDDDDDDDDD.",
        "....DDDD....",
        "....RRRR....",
        "...RRRRRR...",
        "...RRRRRR...",
        "..RRRRRRRR..",
    ]

    // MARK: Codex — Tela

    fileprivate static let screenRows = [
        ".FFFFFFFFFF.",
        "FSSSSSSSSSSF",
        "FSSSSSSSSSSF",
        "FSSSSSSSSSSF",
        "FSSSSSSSSSSF",
        "FSSSSSSSSSSF",
        "FSSSSSSSSSSF",
        "FSSSSSSSSSSF",
        ".FFFFFFFFFF.",
        "....KKKK....",
        "..KKKKKKKK..",
    ]

    private func drawTerminal() {
        let frameColor = MascotColor.frame
        let stand = MascotColor.stand
        var screen = MascotColor.screen
        let ink = MascotColor.ink

        let ox = scaled(2)
        var oy = scaled(4)
        var glyphs: [(Int, Int)] = []
        var cursor: (Int, Int)? = nil

        let prompt = [(2, 3), (3, 4), (2, 5)] // ">"
        switch mood {
        case .idle:
            glyphs = prompt
            if !blinking { cursor = (5, 5) }
        case .working:
            if ticks % 4 == 2 { oy -= px }
            glyphs = prompt
            let typed = (ticks / 2) % 6
            for i in 0..<typed { glyphs.append((5 + i, 5)) }
            if ticks % 2 == 0, 5 + typed <= 10 { cursor = (5 + typed, 5) }
            // linha de saída subindo
            if typed > 3 { glyphs += [(2, 2), (3, 2), (4, 2)] }
        case .attention:
            if ticks % 4 < 2 { screen = NSColor(red: 0.85, green: 0.55, blue: 0.10, alpha: 1) }
            glyphs = [(5, 2), (5, 3), (5, 4), (5, 6)] // "!"
        case .done:
            if ticks % 8 < 3 { oy -= px }
            glyphs = [(3, 4), (4, 5), (5, 6), (6, 5), (7, 4), (8, 3)] // check
        }

        paint(Self.screenRows, palette: ["F": frameColor, "S": screen, "K": stand], ox: ox, oy: oy)
        for g in glyphs { dot(g.0, g.1, ink, ox: ox, oy: oy) }
        if let cursor {
            dot(cursor.0, cursor.1 + 1, ink, ox: ox, oy: oy)
        }
    }
}

// MARK: - Versão miúda, sem margem, pro mostrador da Control Strip

extension MascotView {
    /// 12 x 11 pixels do desenho. Coordenadas com o y pra baixo.
    static func drawSmall(_ kind: MascotKind, px: CGFloat, at origin: NSPoint) {
        if let icon = AppIcon.image(kind) {
            AppIcon.draw(icon, side: 15 * px, center: NSPoint(x: origin.x + 6 * px, y: origin.y + 5.5 * px))
            return
        }
        NSGraphicsContext.current?.shouldAntialias = false
        defer { NSGraphicsContext.current?.shouldAntialias = true }
        func dot(_ x: Int, _ y: Int, _ color: NSColor) {
            color.setFill()
            NSRect(x: origin.x + CGFloat(x) * px, y: origin.y + CGFloat(y) * px, width: px, height: px).fill()
        }
        let rows: [String]
        let palette: [Character: NSColor]
        switch kind {
        case .claude: (rows, palette) = (sparkNormal, ["B": MascotColor.body, "H": MascotColor.highlight, "E": MascotColor.eye])
        case .codex: (rows, palette) = (screenRows, ["F": MascotColor.frame, "S": MascotColor.screen, "K": MascotColor.stand])
        case .antigravity: (rows, palette) = (saucerRows, MascotColor.saucer)
        }
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() { if let color = palette[ch] { dot(x, y, color) } }
        }
        if kind == .codex {
            for (x, y) in [(2, 3), (3, 4), (2, 5), (5, 6), (6, 6)] { dot(x, y, MascotColor.ink) }
        }
    }
}
