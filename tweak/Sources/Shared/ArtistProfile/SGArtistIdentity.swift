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
              let props = SGStoredField.child(configuration, "props") else { return nil }
        if let blurred = SGStoredField.child(props, "isBlurred") as? Bool {
            if blurred { return nil }
            return (SGStoredField.child(props, "uri") as? URL)?.absoluteString
        }
        let source: Any
        if let social = SGStoredField.child(props, "socialTopArtist") {
            guard SGStoredField.child(props, "isPlaceholder") as? Bool == false else { return nil }
            source = social
        } else {
            source = props
        }
        guard let top = SGStoredField.child(source, "topArtist"),
              let artist = SGStoredField.child(top, "artist") else { return nil }
        return (SGStoredField.child(artist, "uri") as? URL)?.absoluteString
    }
}

@objc(SGArtistHeaderField)
final class SGArtistHeaderField: NSObject {
    @objc static func uri(_ header: AnyObject) -> NSString? {
        guard let url = SGStoredField.child(header, "uri") as? URL else { return nil }
        return url.absoluteString as NSString
    }
}
