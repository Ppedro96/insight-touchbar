// Textos curtos e checagem de comando perigoso.

import AppKit

/// Português se o Mac estiver em português, inglês nos outros. `defaults write marketing.insight360.touchbar lang en` força.
let isPortuguese = (UserDefaults.standard.string(forKey: "lang") ?? Locale.preferredLanguages.first ?? "en").hasPrefix("pt")
func t(_ pt: String, _ en: String) -> String { isPortuguese ? pt : en }

enum Text {
    static func compact(_ value: String, limit: Int = 300) -> String {
        String(value.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(limit))
    }

    static func toolName(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return t("Permissão", "Permission") }
        if raw.hasPrefix("mcp__") {
            let parts = raw.dropFirst(5).components(separatedBy: "__")
            return parts.joined(separator: " › ")
        }
        return raw
    }

    static func elapsed(since date: Date, now: Date = Date()) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(String(format: "%02d", s % 60))s" }
        return "\(s / 3600)h \(String(format: "%02d", (s % 3600) / 60))m"
    }

    static func reset(_ date: Date?, now: Date = Date()) -> String? {
        guard let date, date > now else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: isPortuguese ? "pt_BR" : "en_US")
        f.dateFormat = Calendar.current.isDate(date, inSameDayAs: now) ? "HH:mm" : "EEE HH:mm"
        return f.string(from: date)
    }

    static func usageColor(_ percent: Int) -> NSColor {
        percent >= 95 ? .systemRed : (percent >= 80 ? .systemOrange : .systemGreen)
    }
}

/// Comando que apaga, derruba ou sobrescreve: pede um segundo toque antes de permitir.
enum Danger {
    /// O hook manda no máximo 1200 letras. Chegando nesse tamanho, o fim pode ter sido cortado.
    static let hookLimit = 1200

    private static let patterns = [
        // arquivos e discos
        #"\brm\s+(-\S+\s+)*-(-recursive|-force|[a-zA-Z]*[rRf])"#, #"\bfind\b.*\s-(delete\b|exec\s+rm\b)"#,
        #"\b(shred|mkfs\S*|wipefs)\b"#, #"\bdd\s+.*\bof="#, #"\bdd\s+if="#, #">\s*/dev/(r?disk|sd|nvme)"#,
        #"\bdiskutil\s+(\S+\s+)?(erase|partition|delete)"#, #"\btruncate\s+-"#, #"\bch(mod|own)\s+(-\S+\s+)*-(-recursive|[a-zA-Z]*R)"#,
        #"\brsync\b.*\s--delete"#,
        // git
        #"\bgit\b.*\bpush\b.*(\s--force|\s-f\b|\s--mirror|\s--delete)"#, #"\bgit\b.*\breset\s+--hard"#,
        #"\bgit\b.*\bclean\s+-[a-zA-Z]*f"#, #"\bgit\b.*\bbranch\s+-D\b"#, #"\bgit\s+filter-(repo|branch)\b"#,
        // máquinas, contêineres e serviços
        #"\bsudo\b"#, #"\bssh\b"#, #"\b(shutdown|reboot|halt|poweroff)\b"#, #"\b(kill|killall|pkill)\b"#,
        #"\blaunchctl\s+(bootout|unload|remove)"#, #"\bsystemctl\s+(\S+\s+)*(stop|disable|mask|restart)\b"#,
        #"\bdocker\b.*\b(down|prune|rm|rmi|kill|stop)\b"#, #"\bkubectl\s+delete\b"#, #"\bterraform\s+(destroy|apply)\b"#,
        #"\b(pct|qm)\s+(destroy|stop|shutdown|rollback|restore)\b"#, #"\b(zfs|zpool)\s+(destroy|rollback)\b"#,
        // banco
        #"(?i)\bdrop\s+(table|database|schema|view|index|column|policy|function)\b"#, #"(?i)\btruncate\s+(table\s+)?\w"#,
        #"(?i)\bdelete\s+from\b"#, #"(?i)\bupdate\s+\S+\s+set\b"#, #"(?i)\balter\s+table\b"#,
        // baixar e executar
        #"\b(curl|wget)\b[^|]*\|\s*(sudo\s+)?(ba|z)?sh\b"#,
    ]

    static func isRisky(_ text: String) -> Bool {
        if text.count >= hookLimit { return true }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return patterns.contains { line.range(of: $0, options: .regularExpression) != nil }
    }
}
