// Ações rápidas com Claude ou Codex em foco: nova conversa, print colado no chat e prompts salvos.
// Colar usa ⌘V simulado (precisa da permissão de Acessibilidade); nada é enviado sozinho.

import AppKit

struct SavedPrompt: Codable, Equatable {
    let title: String
    let text: String
}

enum Actions {
    static let promptsURL = Paths.home.appendingPathComponent(".config/insight-touchbar/prompts.json")

    static let defaultPrompts: [SavedPrompt] = [
        SavedPrompt(title: t("Continua", "Continue"), text: t("Continua de onde parou.", "Pick up where you left off.")),
        SavedPrompt(title: t("Resumo", "Summary"),
                    text: t("Resume em poucas linhas o que foi feito e o que falta.", "Sum up in a few lines what was done and what is left.")),
        SavedPrompt(title: t("Testa", "Test it"),
                    text: t("Testa ponta a ponta e me mostra a evidência antes de dizer que está pronto.",
                            "Test it end to end and show me the evidence before saying it is done.")),
    ]

    /// Lista editável em ~/.config/insight-touchbar/prompts.json (criada com os padrões na primeira vez).
    static func prompts() -> [SavedPrompt] {
        if let data = try? Data(contentsOf: promptsURL),
           let list = try? JSONDecoder().decode([SavedPrompt].self, from: data), !list.isEmpty {
            return list
        }
        guard !FileManager.default.fileExists(atPath: promptsURL.path) else { return defaultPrompts } // JSON quebrado: não apaga
        try? FileManager.default.createDirectory(at: promptsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        if let data = try? encoder.encode(defaultPrompts) { try? data.write(to: promptsURL, options: .atomic) }
        return defaultPrompts
    }

    static func newConversation(in bundleID: String?) {
        if bundleID == ClaudeWindow.bundleID, let url = URL(string: "claude://claude.ai/new") {
            NSWorkspace.shared.open(url)
        } else {
            activate(bundleID)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { pressKey(45, flags: .maskCommand) } // ⌘N
        }
    }

    /// Seleção de área (igual ⌘⇧4) direto pra área de transferência e cola no app que estava em foco.
    static func printToChat(in bundleID: String?) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-i", "-c"]
            try? process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  NSPasteboard.general.data(forType: .png) != nil || NSPasteboard.general.data(forType: .tiff) != nil
            else { return }
            DispatchQueue.main.async {
                activate(bundleID)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { pressKey(9, flags: .maskCommand) } // ⌘V
            }
        }
    }

    /// Cola o texto na caixa de mensagem (sem enviar) e devolve a área de transferência depois.
    static func insert(_ prompt: SavedPrompt, in bundleID: String?) {
        let pasteboard = NSPasteboard.general
        let previous = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        pasteboard.setString(prompt.text, forType: .string)
        activate(bundleID)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            pressKey(9, flags: .maskCommand)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                guard let previous else { return }
                pasteboard.clearContents()
                pasteboard.setString(previous, forType: .string)
            }
        }
    }

    static func activate(_ bundleID: String?) {
        guard let bundleID,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
        app.activate(options: [.activateAllWindows])
    }

    static func pressKey(_ key: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
