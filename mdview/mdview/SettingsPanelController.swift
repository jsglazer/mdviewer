import AppKit
import MarkdownRenderKit
import SwiftUI

final class SettingsPanelController {
    static let shared = SettingsPanelController()
    private var panel: NSPanel?
    private init() {}

    func show() {
        if panel == nil {
            let newPanel = UtilityPanel.make(
                title: "Settings",
                size: NSSize(width: 480, height: 680),
                minSize: NSSize(width: 380, height: 300)
            )
            newPanel.contentView = NSHostingView(
                rootView: SettingsView().devStyle(MDStyle.store, requested: nil))
            panel = newPanel
        }
        if let panel { UtilityPanel.present(panel) }
    }
}
