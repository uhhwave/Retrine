import UIKit

@objc(SGStockTabItems)
final class SGStockTabItems: NSObject {
    // TabBarView.items is a let [NavigationUI_TabBarAPI.TabBarItem], not an NSArray ivar.
    @MainActor @objc(pagesIn:)
    static func pages(in bar: UIView) -> [String: String]? {
        guard class_getInstanceVariable(type(of: bar), "items") != nil else { return nil }
        guard let items = Mirror(reflecting: bar).descendant("items") as? [Any] else { return [:] }
        var pages: [String: String] = [:]
        for item in items {
            let fields = Mirror(reflecting: item)
            guard fields.displayStyle == .struct,
                  let title = fields.descendant("title") as? String, !title.isEmpty,
                  let uri = fields.descendant("viewURI") as? URL, uri.scheme == "spotify",
                  pages[title] == nil else { return [:] }
            pages[title] = uri.absoluteString
        }
        return pages
    }
}
