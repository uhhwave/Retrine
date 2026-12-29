import UIKit

struct TabBarItem {
    let title: String
    let viewURI: URL
}

@objc(HarnessStockBar)
final class HarnessStockBar: UIView {
    let items = [
        TabBarItem(title: "Start", viewURI: URL(string: "spotify:home")!),
        TabBarItem(title: "Lookup", viewURI: URL(string: "spotify:search")!)
    ]
}
