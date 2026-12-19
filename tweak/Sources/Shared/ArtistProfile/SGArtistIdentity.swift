import Foundation

@objc(SGArtistHeaderField)
final class SGArtistHeaderField: NSObject {
    @objc static func uri(_ header: AnyObject) -> NSString? {
        guard let url = SGStoredField.child(header, "uri") as? URL else { return nil }
        return url.absoluteString as NSString
    }
}
