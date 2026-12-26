import UIKit

@objc(SGRHomeCardAlbum)
final class SGRHomeCardAlbum: NSObject {
    static func child(_ value: Any, _ label: String) -> Any? {
        guard let found = Mirror(reflecting: value).children.first(where: { $0.label == label })?.value else { return nil }
        let mirror = Mirror(reflecting: found)
        return mirror.displayStyle == .optional ? mirror.children.first?.value : found
    }

    @objc(albumIn:) static func album(in element: UIView) -> [String]? {
        guard let runtime = child(element, "runtime"), let props = child(runtime, "props"),
              let link = (child(props, "uri") as? URL)?.absoluteString, link.hasPrefix("spotify:album:"),
              let title = child(props, "title").flatMap({ child($0, "text") }) as? String else { return nil }
        return [link, title]
    }
}
