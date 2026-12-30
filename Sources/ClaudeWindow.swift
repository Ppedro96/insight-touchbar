// Estado real das conversas do Claude Desktop, lido pela Acessibilidade do macOS:
// - botão "Interromper resposta" visível  → está gerando
// - botões "Permitir…" visíveis           → pedido de permissão esperando você
// A varredura completa da janela é cara (~250ms), então ela só acontece pra achar a
// região da caixa de mensagem; depois só essa região é lida (barato), a cada 2s.

import AppKit
import ApplicationServices

struct ClaudeWindowState: Equatable {
    var generating: Bool
    var needsPermission: Bool
}

enum ClaudeWindow {
    static let bundleID = "com.anthropic.claudefordesktop"

    private static let stopPattern = "interromper resposta|parar resposta|stop response|stop generating"
    private static let composerPattern = stopPattern + "|enviar mensagem|send message"
    private static let allowPattern = "permitir uma vez|sempre permitir|permitir sempre|permitir para|permitir neste|allow once|always allow|allow for|allow in"

    private static var pid: pid_t = 0
    private static var region: AXUIElement?
    private static var lastDiscovery = Date.distantPast
    private static var askedTrust = false

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Abre o pedido do macOS uma vez (Ajustes > Privacidade > Acessibilidade).
    static func requestTrustOnce() {
        guard !askedTrust, !AXIsProcessTrusted() else { return }
        askedTrust = true
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Chamado numa fila de fundo. nil = Claude fechado ou sem permissão.
    static func poll(now: Date = Date()) -> ClaudeWindowState? {
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            region = nil
            return nil
        }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        if app.processIdentifier != pid {
            pid = app.processIdentifier
            region = nil
            // Electron só expõe a árvore da página com isso ligado.
            AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        if let current = region, !isAlive(current) { region = nil }
        if region == nil, now.timeIntervalSince(lastDiscovery) > 10 {
            lastDiscovery = now
            region = discoverRegion(in: appElement)
        }

        var labels: [String] = []
        if let region { collectButtons(region, depth: 0, maxDepth: 9, budget: 500, into: &labels) }
        // Diálogo separado (folha/janela extra) também pode trazer o pedido de permissão.
        if let windows = value(appElement, kAXWindowsAttribute) as? [AXUIElement], windows.count > 1 {
            for window in windows.dropFirst() { collectButtons(window, depth: 0, maxDepth: 8, budget: 200, into: &labels) }
        }
        let joined = labels.joined(separator: "\n")
        return ClaudeWindowState(
            generating: matches(joined, stopPattern),
            needsPermission: matches(joined, allowPattern))
    }

    // MARK: Internos

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var result: AnyObject?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }

    private static func isAlive(_ element: AXUIElement) -> Bool {
        value(element, kAXRoleAttribute) != nil
    }

    private static func label(_ element: AXUIElement) -> String {
        [kAXDescriptionAttribute, kAXTitleAttribute]
            .compactMap { value(element, $0) as? String }
            .joined(separator: " ")
    }

    /// Acha o botão enviar/interromper e sobe alguns níveis: essa região cobre a caixa de mensagem
    /// e o fim da conversa (onde o pedido de permissão aparece).
    private static func discoverRegion(in app: AXUIElement) -> AXUIElement? {
        var queue: [(AXUIElement, Int)] = [(app, 0)]
        var visited = 0
        while !queue.isEmpty, visited < 4000 {
            let (element, depth) = queue.removeFirst()
            visited += 1
            if (value(element, kAXRoleAttribute) as? String) == kAXButtonRole as String,
               matches(label(element), composerPattern) {
                var node = element
                for _ in 0..<5 {
                    guard let parent = value(node, kAXParentAttribute) else { break }
                    node = parent as! AXUIElement
                }
                return node
            }
            if depth < 45, let children = value(element, kAXChildrenAttribute) as? [AXUIElement] {
                queue.append(contentsOf: children.map { ($0, depth + 1) })
            }
        }
        return nil
    }

    private static func collectButtons(_ element: AXUIElement, depth: Int, maxDepth: Int, budget: Int,
                                       into labels: inout [String]) {
        var remaining = budget
        var stack: [(AXUIElement, Int)] = [(element, depth)]
        while remaining > 0, let item = stack.popLast() {
            let (node, level) = item
            remaining -= 1
            if (value(node, kAXRoleAttribute) as? String) == kAXButtonRole as String {
                let text = label(node)
                if !text.isEmpty { labels.append(text) }
            }
            if level < maxDepth, let children = value(node, kAXChildrenAttribute) as? [AXUIElement] {
                stack.append(contentsOf: children.map { ($0, level + 1) })
            }
        }
    }
}
