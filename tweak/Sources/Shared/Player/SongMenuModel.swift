import Foundation

@objc(SGSongMenuModel)
final class SGSongMenuModel: NSObject {
    @objc let uri: String
    @objc let album: String?
    @objc let trackTitle: String?
    @objc let artist: String?
    private static var key: UInt8 = 0

    private init(_ uri: String, album: String? = nil, title: String? = nil, artist: String? = nil) {
        self.uri = SGSongMenuCanonicalURI(uri)
        self.album = album
        self.trackTitle = title
        self.artist = artist
    }

    // The legacy adapter copies each task into ContextMenuItem.action.data.
    // Attach to those per-menu tasks, not a shared action or a presenting window.
    @objc(record:uri:album:title:artist:)
    static func record(_ actions: [NSObject], uri: String?, album: String?, title: String?, artist: String?) {
        let model = uri.map { SGSongMenuModel($0, album: album, title: title, artist: artist) }
        for task in actions where NSStringFromClass(type(of: task)) == "SPTContextMenuTaskAction" {
            objc_setAssociatedObject(task, &key, model, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    static func object(_ owner: NSObject, _ getter: String) -> NSObject? {
        let selector = NSSelectorFromString(getter)
        guard owner.responds(to: selector) else { return nil }
        return owner.perform(selector)?.takeUnretainedValue() as? NSObject
    }

    private static func song(_ data: NSObject) -> SGSongMenuModel? {
        var action = data
        if NSStringFromClass(type(of: data)) == "SPTContextMenuTaskAction" {
            if let model = objc_getAssociatedObject(data, &key) as? SGSongMenuModel { return model }
            guard let resolved = object(data, "resolvedAction") ?? object(data, "action") else { return nil }
            action = resolved
        }
        // Only a row's subject identifies the sheet. In particular GoToAlbumAction.albumURL,
        // the logging page and the source playlist are not the subject.
        let field: String
        switch String(describing: type(of: action)) {
        case "TrackCreditsContextMenuAction": field = "trackUri"
        case "ACUAddToPlaylistAction", "ACUQuickAddToPlaylistAction": field = "entityURL"
        case "LegacyStartRadioAction": field = "seedURI"
        case "ACUAlbumCollectionAction": field = "albumURL"
        case "ATPAddToPlaylistAction": field = "url"
        case "CollectionFollowAction": field = "entityUri"
        case "PlayNextAction":
            guard let track = SGStoredField.child(action, "track") as? NSObject,
                  let value = object(track, "URI"),
                  let uri = (value as? URL)?.absoluteString ?? value as? String else { return nil }
            let metadata = object(track, "metadata") as? NSDictionary
            return SGSongMenuModel(uri, album: metadata?["album_title"] as? String,
                                   title: metadata?["title"] as? String, artist: metadata?["artist_name"] as? String)
        default: return nil
        }
        guard let uri = SGStoredField.child(action, field) as? URL else { return nil }
        return SGSongMenuModel(uri.absoluteString)
    }

    static func actions(_ sheet: AnyObject) -> [NSObject] {
        guard let coordinator = SGStoredField.child(sheet, "viewCoordinator"),
              let stored = SGStoredField.child(coordinator, "tableBinder"),
              let binder = Mirror(reflecting: stored).children.first?.value else { return [] }
        var actions = [NSObject]()
        for field in ["priorityItems", "listItems"] {
            guard let rows = SGStoredField.child(binder, field) as? [Any] else { continue }
            for row in rows {
                guard let item = Mirror(reflecting: row).children.first, item.label == "action",
                      let data = SGStoredField.child(item.value, "data") as? NSObject else { continue }
                actions.append(data)
            }
        }
        return actions
    }

    @objc static func model(_ sheet: AnyObject) -> SGSongMenuModel? {
        var result: SGSongMenuModel?
        for data in actions(sheet) {
            guard let candidate = song(data) else { continue }
            guard let previous = result else { result = candidate; continue }
            guard previous.uri == candidate.uri else { return nil }
            if candidate === previous { continue }
            result = SGSongMenuModel(candidate.uri,
                                     album: candidate.album?.isEmpty == false ? candidate.album : previous.album,
                                     title: candidate.trackTitle?.isEmpty == false ? candidate.trackTitle : previous.trackTitle,
                                     artist: candidate.artist?.isEmpty == false ? candidate.artist : previous.artist)
        }
        return result
    }
}
