import Foundation

extension SGStoredField {
    @objc(previousImageURLOn:)
    static func previousImageURL(on image: AnyObject) -> NSURL? {
        child(image, "previousURL") as? URL as NSURL?
    }
}

@objc(SGStatsArtist)
final class SGStatsArtist: NSObject {
    @objc static func uri(_ content: AnyObject) -> String? {
        guard let configuration = SGStoredField.child(content, "elementConfiguration"),
              let props = SGStoredField.child(configuration, "props"),
              SGStoredField.child(props, "isBlurred") as? Bool == false,
              let uri = SGStoredField.child(props, "uri") as? URL else { return nil }
        return uri.absoluteString
    }
}

@objc(SGArtistHeaderField)
final class SGArtistHeaderField: NSObject {
    @objc static func uri(_ header: AnyObject) -> NSString? {
        guard let url = SGStoredField.child(header, "uri") as? URL else { return nil }
        return url.absoluteString as NSString
    }
}
