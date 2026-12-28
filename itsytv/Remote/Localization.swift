import Foundation

/// The string in the user's language (Localizable.xcstrings), for text that AppKit draws or that is
/// passed around as a plain `String`. SwiftUI's own literals are looked up by SwiftUI.
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}
