import UIKit

@objc(SGRSearchResultAlbum)
final class SGRSearchResultAlbum: NSObject {
    @objc(albumIn:) static func album(in element: UIView) -> [String]? {
        let child = SGRHomeCardAlbum.child
        guard let entity = entity(in: element),
              let artists = child(entity, "artists"), let first = Mirror(reflecting: artists).children.first?.value,
              let artist = child(first, "name") as? String else { return nil }
        let album = child(entity, "album") ?? entity
        guard let link = (child(album, "uri") as? URL)?.absoluteString, link.hasPrefix("spotify:album:"),
              let title = child(album, "name") as? String else { return nil }
        return [link, title, artist]
    }

    @objc(resultIn:) static func result(in element: UIView) -> [String]? {
        let child = SGRHomeCardAlbum.child
        guard let entity = entity(in: element), let uri = (child(entity, "uri") as? URL)?.absoluteString else { return nil }
        return [uri, (child(entity, "imageURI") as? URL)?.absoluteString ?? ""]
    }

    private static func entity(in element: UIView) -> Any? {
        let child = SGRHomeCardAlbum.child
        guard let runtime = child(element, "runtime"), let props = child(runtime, "props") else { return nil }
        return child(props, "entity") ?? resultsEntity(props)
    }

    private static func resultsEntity(_ props: Any) -> Any? {
        guard let row = Mirror(reflecting: props).children.first?.value,
              let rowProps = SGRHomeCardAlbum.child(row, "props") else { return nil }
        return SGRHomeCardAlbum.child(rowProps, "entity")
    }
}
