import AppKit
import SwiftUI

/// One pane of the Settings window. The order here is the order of the tabs.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case shortcuts
    case refine
    case quickAI
    case lookup
    case models
    case about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: return "General"
        case .shortcuts: return "Shortcuts"
        case .refine: return "Refine"
        case .quickAI: return "Quick AI"
        case .lookup: return "Lookup"
        case .models: return "Models"
        case .about: return "About"
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "gearshape"
        case .shortcuts: return "command"
        case .refine: return "wand.and.stars"
        case .quickAI: return "bubble.left.and.text.bubble.right"
        case .lookup: return "magnifyingglass"
        case .models: return "cpu"
        case .about: return "info.circle"
        }
    }
}

extension SettingsSection {
    /// The pane's SwiftUI content.
    @MainActor
    var pane: AnyView {
        switch self {
        case .general: return AnyView(GeneralSettingsView())
        case .shortcuts: return AnyView(ShortcutsSettingsView())
        case .refine: return AnyView(RefineSettingsView())
        case .quickAI: return AnyView(QuickAISettingsView())
        case .lookup: return AnyView(LookupSettingsView())
        case .models: return AnyView(ModelsSettingsView())
        case .about: return AnyView(AboutSettingsView())
        }
    }
}

/// The Settings window's content: AppKit's own settings-window pattern, a tab view
/// controller whose tabs live in the window toolbar (`.toolbar` tab style). Paired
/// with the window's `.preference` toolbar style, that gives the icon-over-label
/// toolbar buttons of System Settings-era apps and Raycast, with the selection,
/// keyboard behaviour and Liquid Glass all drawn by the system.
///
/// Each pane is SwiftUI, hosted in its own controller.
final class SettingsTabViewController: NSTabViewController {
    init(initialSection: SettingsSection = .general) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        // The window keeps its "Propr Settings" title; the selected toolbar item
        // already says which pane is showing.
        canPropagateSelectedChildViewControllerTitle = false

        for section in SettingsSection.allCases {
            let hosting = NSHostingController(rootView: section.pane)
            // The window sets the size; SwiftUI fills it rather than sizing it, so
            // switching panes does not jump the window around.
            hosting.sizingOptions = []
            let item = NSTabViewItem(viewController: hosting)
            item.label = section.title
            item.image = NSImage(systemSymbolName: section.systemImage, accessibilityDescription: section.title)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(scale: .large))
            item.identifier = section.rawValue
            addTabViewItem(item)
        }
        select(initialSection)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// A fixed space between neighbouring tabs, so the pane buttons do not sit
    /// shoulder to shoulder. The header documents adding items this way.
    override func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        let tabs = super.toolbarDefaultItemIdentifiers(toolbar)
        return tabs.enumerated().flatMap { index, id in
            index == 0 ? [id] : [.space, id]
        }
    }

    override func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        super.toolbarAllowedItemIdentifiers(toolbar) + [.space]
    }

    var selectedSection: SettingsSection? {
        guard selectedTabViewItemIndex >= 0 else { return nil }
        return SettingsSection.allCases[selectedTabViewItemIndex]
    }

    func select(_ section: SettingsSection) {
        guard let index = SettingsSection.allCases.firstIndex(of: section) else { return }
        selectedTabViewItemIndex = index
    }
}
