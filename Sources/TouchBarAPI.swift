// API privada da Touch Bar: DFRFoundation + NSTouchBar em modo de sistema.

import AppKit

enum DFR {
    private static let handle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW)

    private typealias PresenceFn = @convention(c) (NSString, Bool) -> Void
    private typealias BoolFn = @convention(c) (Bool) -> Void
    private typealias ItemFn = @convention(c) (AnyObject, Selector, NSTouchBarItem) -> Void
    private typealias BarFn = @convention(c) (AnyObject, Selector, NSTouchBar) -> Void
    private typealias PresentFn = @convention(c) (AnyObject, Selector, NSTouchBar, Int64, NSString) -> Void

    private static let presentName = "presentSystemModalTouchBar:placement:systemTrayItemIdentifier:"

    static var isAvailable: Bool {
        handle != nil
            && classIMP(NSTouchBar.self, presentName) != nil
            && classIMP(NSTouchBarItem.self, "addSystemTrayItem:") != nil
    }

    private static func classIMP(_ cls: AnyClass, _ name: String) -> IMP? {
        guard let method = class_getClassMethod(cls, NSSelectorFromString(name)) else { return nil }
        return method_getImplementation(method)
    }

    static func setControlStripPresence(_ id: NSTouchBarItem.Identifier, _ present: Bool) {
        guard let handle, let sym = dlsym(handle, "DFRElementSetControlStripPresenceForIdentifier") else { return }
        unsafeBitCast(sym, to: PresenceFn.self)(id.rawValue as NSString, present)
    }

    static func showsCloseBoxWhenFrontMost(_ value: Bool) {
        guard let handle, let sym = dlsym(handle, "DFRSystemModalShowsCloseBoxWhenFrontMost") else { return }
        unsafeBitCast(sym, to: BoolFn.self)(value)
    }

    static func addSystemTrayItem(_ item: NSTouchBarItem) { callItem("addSystemTrayItem:", item) }
    static func removeSystemTrayItem(_ item: NSTouchBarItem) { callItem("removeSystemTrayItem:", item) }

    private static func callItem(_ name: String, _ item: NSTouchBarItem) {
        guard let imp = classIMP(NSTouchBarItem.self, name) else { return }
        unsafeBitCast(imp, to: ItemFn.self)(NSTouchBarItem.self as AnyObject, NSSelectorFromString(name), item)
    }

    static func present(_ bar: NSTouchBar, placement: Int64, trayID: NSTouchBarItem.Identifier) {
        guard let imp = classIMP(NSTouchBar.self, presentName) else { return }
        unsafeBitCast(imp, to: PresentFn.self)(
            NSTouchBar.self as AnyObject, NSSelectorFromString(presentName), bar, placement, trayID.rawValue as NSString)
    }

    static func minimize(_ bar: NSTouchBar) { callBar("minimizeSystemModalTouchBar:", bar) }
    static func dismiss(_ bar: NSTouchBar) { callBar("dismissSystemModalTouchBar:", bar) }

    private static func callBar(_ name: String, _ bar: NSTouchBar) {
        guard let imp = classIMP(NSTouchBar.self, name) else { return }
        unsafeBitCast(imp, to: BarFn.self)(NSTouchBar.self as AnyObject, NSSelectorFromString(name), bar)
    }
}
