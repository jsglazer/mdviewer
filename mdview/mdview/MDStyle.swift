import MarkdownRenderKit

/// DevStyle (https://github.com/jsglazer/devstyle): mdview's one style store. It reads the shared
/// style folder (`~/Library/Group Containers/PWGXN26URQ.com.jsglazer.devstyle/DevStyle/`, reached
/// through the App Group entitlement), keeps mdview's own choice in UserDefaults
/// (`DevStylePreference`), and re-applies within a moment when another app or an edit changes the
/// folder. The preview, the editor, the sidebars, View ▸ Style Profile and Settings ▸ Style all
/// read it.
@MainActor
enum MDStyle {
    static let store = DevStyleStore()
}
