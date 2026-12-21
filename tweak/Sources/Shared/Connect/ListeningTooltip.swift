import SwiftUI

private protocol TooltipWrapper {
    var wrappedContent: Any { get }
}

extension ModifiedContent: TooltipWrapper {
    fileprivate var wrappedContent: Any { content }
}

@objc(SGListeningTooltip)
final class SGListeningTooltip: NSObject {
    // Spotify's TooltipViewHostController wraps ElementView in erased environment modifiers.
    @MainActor @objc(titleIn:)
    static func title(in controller: UIViewController) -> String? {
        guard let host = controller as? UIHostingController<AnyView> else { return nil }
        var view: Any = host.rootView
        while true {
            if let erased = view as? AnyView {
                guard let inner = Mirror(reflecting: erased).descendant("storage", "view") else { return nil }
                view = inner
            } else if let wrapper = view as? TooltipWrapper {
                view = wrapper.wrappedContent
            } else {
                return Mirror(reflecting: view).descendant("props", "text", "text") as? String
            }
        }
    }
}
