import Foundation

/// Where the remote opens: straight under the menu bar icon, centred on it, and pulled back inside
/// the screen when the icon sits near an edge.
enum PanelPlacement {
    static let edgeMargin: CGFloat = 8

    /// - Parameters:
    ///   - iconFrame: The menu bar icon in screen coordinates (origin at the bottom left).
    ///   - visibleFrame: The icon's screen without the menu bar and the Dock; nil when unknown.
    /// - Returns: The window's bottom-left corner.
    static func origin(below iconFrame: CGRect, panelSize: CGSize, visibleFrame: CGRect?) -> CGPoint {
        var x = iconFrame.midX - panelSize.width / 2
        var y = iconFrame.minY - panelSize.height
        if let visibleFrame {
            let maxX = visibleFrame.maxX - edgeMargin - panelSize.width
            let minX = visibleFrame.minX + edgeMargin
            x = max(minX, min(x, maxX))
            // A short screen: keep the top of the remote under the menu bar and let the bottom go.
            y = min(y, visibleFrame.maxY - panelSize.height)
        }
        return CGPoint(x: x.rounded(), y: y.rounded())
    }
}
