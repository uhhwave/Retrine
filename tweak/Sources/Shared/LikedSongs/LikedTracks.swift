import UIKit

@MainActor private protocol LikedPlaylistSource {
    var playlistIdentifiers: [Any] { get }
    func isSupplementary(_ path: IndexPath) -> Bool
}

extension UICollectionViewDiffableDataSource: LikedPlaylistSource {
    private func afterItems(_ section: SectionIdentifierType) -> Bool {
        Mirror(reflecting: section).descendant("afterItemListSection") != nil
    }

    fileprivate var playlistIdentifiers: [Any] {
        let state = snapshot()
        var items = [Any]()
        for section in state.sectionIdentifiers where !afterItems(section) {
            items.append(contentsOf: state.itemIdentifiers(inSection: section))
        }
        return items
    }

    fileprivate func isSupplementary(_ path: IndexPath) -> Bool {
        if let section = sectionIdentifier(for: path.section), afterItems(section) { return true }
        guard let identifier = itemIdentifier(for: path) else { return false }
        return Mirror(reflecting: identifier).children.first?.label == "sectionElement"
    }
}

@objc(SGLikedTracks)
final class SGLikedTracks: NSObject {
    @MainActor @objc(isSupplementary:inList:)
    static func isSupplementary(_ path: IndexPath, in list: UICollectionView) -> Bool {
        (list.dataSource as? LikedPlaylistSource)?.isSupplementary(path) == true
    }

    @objc(playlistModel:)
    static func playlistModel(_ controller: NSObject) -> NSObject? {
        SGStoredField.child(controller, "playlistViewModel") as? NSObject
    }

    @MainActor @objc(searchFieldIn:)
    static func searchField(in controller: NSObject) -> UITextField? {
        SGStoredField.child(controller, "searchTextField") as? UITextField
    }

    @objc(renderedTrackIn:disabled:)
    static func renderedTrack(in content: NSObject, disabled: UnsafeMutablePointer<ObjCBool>?) -> Any? {
        guard let configuration = SGStoredField.child(content, "elementConfiguration") else { return nil }
        guard let props = SGStoredField.child(configuration, "props"),
              let item = SGStoredField.child(props, "item") else { return NSNull() }
        return trackURL(item, disabled: disabled)
    }

    @objc(legacyTrackIn:disabled:)
    static func legacyTrack(in view: NSObject, disabled: UnsafeMutablePointer<ObjCBool>?) -> Any? {
        guard let optional = SGStoredField.child(view, "track"),
              let track = Mirror(reflecting: optional).children.first?.value else { return nil }
        return trackURL(track, disabled: disabled)
    }

    private static func trackURL(_ item: Any, disabled: UnsafeMutablePointer<ObjCBool>? = nil) -> Any {
        // A known non-track or recommendation must not fall through to the legacy menu identifier.
        guard SGStoredField.child(item, "isRecommendation") as? Bool != true,
              let url = SGStoredField.child(item, "url") as? URL else { return NSNull() }
        disabled?.pointee = ObjCBool(SGStoredField.child(item, "isEnabled") as? Bool == false ||
                                    SGStoredField.child(item, "isPlayStatePlayable") as? Bool == false)
        return url
    }

    private static func playlistItems(_ model: Any) -> (any RandomAccessCollection)? {
        SGStoredField.child(model, "tracks") as? any RandomAccessCollection
            ?? SGStoredField.child(model, "items") as? any RandomAccessCollection
    }

    private static func rows(_ owner: Any) -> [Any] {
        if let sections = SGStoredField.child(owner, "sections") as? any RandomAccessCollection {
            let items: [Any] = sections.flatMap { playlistItems($0)?.map { $0 as Any } ?? [] }
            if items.contains(where: { trackURL($0) is URL }) { return items }
        }
        return playlistItems(owner)?.map { $0 as Any } ?? []
    }

    @MainActor @objc(searchMetadataIn:source:)
    static func searchMetadata(in controller: NSObject, source: NSObject?) -> [String: [String]] {
        var metadata = [String: [String]]()
        for owner in [source, playlistModel(controller)].compactMap({ $0 }) {
            for item in rows(owner) {
                guard let url = trackURL(item) as? URL,
                      let title = SGStoredField.child(item, "name") as? String
                        ?? SGStoredField.child(item, "title") as? String else { continue }
                let artists = SGStoredField.child(item, "artists") as? any RandomAccessCollection
                let names = artists?.compactMap { SGStoredField.child($0, "name") as? String } ?? []
                let album = SGStoredField.child(item, "albumName") as? String ?? ""
                metadata[url.absoluteString] = [title, names.joined(separator: ", "), album]
            }
        }
        return metadata
    }

    // FTP's SectionItemIdentifier carries the URL even for rows outside the metadata subscription window.
    private static func playlistIdentifiers(_ identifiers: [Any]) -> [URL]? {
        var urls = [URL]()
        for identifier in identifiers {
            let value = Mirror(reflecting: identifier)
            guard value.displayStyle == .enum, let entry = value.children.first else { return nil }
            if entry.label == "sectionElement" { continue }
            guard entry.label == "playlistTrack",
                  let url = Mirror(reflecting: entry.value).descendant("track") as? URL else { return nil }
            urls.append(url)
        }
        return urls.isEmpty ? nil : urls
    }

    @MainActor @objc(playlistRowsIn:source:filtered:)
    static func playlistRows(in controller: NSObject, source: NSObject?, filtered: Bool) -> [Any]? {
        let snapshot = (source as? LikedPlaylistSource)?.playlistIdentifiers
        if let snapshot, let urls = playlistIdentifiers(snapshot) { return urls }
        // Search shares the full playlist model. Only the displayed snapshot is filtered.
        if filtered { return nil }
        if let coordinator = SGStoredField.child(controller, "cellProviderCoordinator"),
           let optional = SGStoredField.child(coordinator, "currentSections"),
           let sections = Mirror(reflecting: optional).children.first?.value,
           let identifiers = SGStoredField.child(sections, "allIdentifiers") as? [Any],
           let urls = playlistIdentifiers(identifiers) {
            return urls
        }
        if let snapshot {
            let urls = snapshot.map { trackURL($0) }
            if urls.contains(where: { $0 is URL }) { return urls }
        }
        for owner in [source, playlistModel(controller)].compactMap({ $0 }) {
            let urls = rows(owner).map { trackURL($0) }
            if urls.contains(where: { $0 is URL }) { return urls }
        }
        return nil
    }

    @objc(artistRowsIn:)
    static func artistRows(in binder: NSObject) -> [Any]? {
        guard let model = artistModel(binder),
              let tracks = SGStoredField.child(model, "tracks") as? any RandomAccessCollection else { return nil }
        return tracks.map { trackURL($0) }
    }

    private static func url<C: RandomAccessCollection>(in tracks: C, row: Int, disabled: UnsafeMutablePointer<ObjCBool>?) -> URL? {
        guard row >= 0, row < tracks.count else { return nil }
        let index = tracks.index(tracks.startIndex, offsetBy: row)
        let track = tracks[index]
        disabled?.pointee = ObjCBool(SGStoredField.child(track, "isPlayStatePlayable") as? Bool == false)
        return SGStoredField.child(track, "url") as? URL
    }

    private static func artistModel(_ binder: NSObject) -> Any? {
        guard let optional = SGStoredField.child(binder, "model") else { return nil }
        return Mirror(reflecting: optional).children.first?.value
    }

    @objc(artistContextIn:)
    static func artistContext(in binder: NSObject) -> URL? {
        guard let model = artistModel(binder),
              let tracks = SGStoredField.child(model, "tracks") as? any RandomAccessCollection,
              let track = tracks.first else { return nil }
        return SGStoredField.child(track, "contextURL") as? URL
    }

    @objc(artistTrackIn:row:disabled:)
    static func artistTrack(in binder: NSObject, row: Int, disabled: UnsafeMutablePointer<ObjCBool>?) -> URL? {
        guard let model = artistModel(binder),
              let tracks = SGStoredField.child(model, "tracks") as? any RandomAccessCollection else { return nil }
        return url(in: tracks, row: row, disabled: disabled)
    }

    @objc(playbackContextIn:shuffling:)
    static func playbackContext(in binder: NSObject, shuffling: UnsafeMutablePointer<ObjCBool>) -> URL? {
        guard let model = artistModel(binder),
              let button = SGStoredField.child(model, "playButtonState"),
              let shuffle = SGStoredField.child(button, "isShuffling") as? Bool,
              let state = SGStoredField.child(model, "playState"),
              let list = SGStoredField.child(state, "list"),
              String(describing: list) != "locked" else { return nil }
        shuffling.pointee = ObjCBool(shuffle)
        return artistContext(in: binder)
    }
}
