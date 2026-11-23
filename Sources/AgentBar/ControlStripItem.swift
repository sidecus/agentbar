import AppKit
import Darwin
import ObjectiveC

final class ControlStripItem {
    // The public AppKit API is limited to the foreground app. Keep the
    // undocumented Control Strip API here and resolve it only at runtime.
    private typealias TrayOperation = @convention(c) (AnyClass, Selector, AnyObject) -> Void
    private typealias StripPresence = @convention(c) (CFString, Bool) -> Void

    private static let identifier = NSTouchBarItem.Identifier("dev.agentbar.control-strip")
    private static let addSelector = NSSelectorFromString("addSystemTrayItem:")
    private static let removeSelector = NSSelectorFromString("removeSystemTrayItem:")

    private let framework: UnsafeMutableRawPointer
    private let add: TrayOperation
    private let remove: TrayOperation
    private let setPresence: StripPresence
    private let item: NSCustomTouchBarItem
    private let button: NSButton
    private var registered = false
    private var displayedIcon: ActivityIcon?

    init?(target: AnyObject, action: Selector) {
        let path = "/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation"
        guard let framework = dlopen(path, RTLD_LAZY | RTLD_LOCAL) else { return nil }
        guard let symbol = dlsym(framework, "DFRElementSetControlStripPresenceForIdentifier"),
              let addMethod = class_getClassMethod(NSTouchBarItem.self, Self.addSelector),
              let removeMethod = class_getClassMethod(NSTouchBarItem.self, Self.removeSelector)
        else {
            dlclose(framework)
            return nil
        }

        self.framework = framework
        add = unsafeBitCast(method_getImplementation(addMethod), to: TrayOperation.self)
        remove = unsafeBitCast(method_getImplementation(removeMethod), to: TrayOperation.self)
        setPresence = unsafeBitCast(symbol, to: StripPresence.self)

        button = NSButton(title: "", target: target, action: action)
        button.imagePosition = .imageOnly
        item = NSCustomTouchBarItem(identifier: Self.identifier)
        item.view = button
    }

    func update(_ display: ActivityPresentation) {
        let icon = display.icon
        if icon != displayedIcon {
            button.image = image(for: icon)
            displayedIcon = icon
        }
        button.setAccessibilityLabel("\(AgentBarBrand.name), \(display.heading)")
        button.setAccessibilityHelp("Open \(CodexHarness.name)")
    }

    private func image(for icon: ActivityIcon) -> NSImage {
        // The Control Strip truncates a separate button title beside an icon.
        // Draw both as one template so they share the same content area.
        let label = NSAttributedString(string: title(for: icon), attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.black
        ])
        let symbol = NSImage(systemSymbolName: icon.artwork.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
        let symbolSize = symbol?.size ?? .zero
        let textSize = label.size()
        let textX = symbolSize.width + (symbol == nil ? 0 : 4)
        let size = NSSize(width: ceil(textX + textSize.width), height: ceil(max(symbolSize.height, textSize.height)))
        let image = NSImage(size: size, flipped: false) { bounds in
            symbol?.draw(in: NSRect(x: 0, y: (bounds.height - symbolSize.height) / 2,
                                   width: symbolSize.width, height: symbolSize.height))
            label.draw(at: NSPoint(x: textX, y: (bounds.height - textSize.height) / 2))
            return true
        }
        image.isTemplate = true
        return image
    }

    private func title(for icon: ActivityIcon) -> String {
        switch icon {
        case .idle: return "Idle"
        case .running: return "Busy"
        case .waiting: return "Wait"
        case .completed: return "Done"
        case .stopped: return "End"
        case .stale: return "Stale"
        case .unavailable: return "Error"
        }
    }

    func setVisible(_ visible: Bool) {
        guard visible != registered else { return }
        let identifier = item.identifier.rawValue as CFString
        if visible {
            add(NSTouchBarItem.self, Self.addSelector, item)
            setPresence(identifier, true)
        } else {
            setPresence(identifier, false)
            remove(NSTouchBarItem.self, Self.removeSelector, item)
        }
        registered = visible
    }

    deinit {
        dlclose(framework)
    }
}
