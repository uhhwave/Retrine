import UIKit

@objc(SGRLibraryItem)
final class SGRLibraryItem: NSObject {
    private static func stock(_ url: URL) -> Bool {
        url.host == "misc.scdn.co" && url.path.hasPrefix("/liked-songs/liked-songs-") && url.pathExtension == "png"
    }

    @objc(stockPlaylistIn:artwork:grid:)
    static func stockPlaylist(in cell: UIView, artwork: UIView, grid: Bool) -> URL? {
        // A reused cell's rendered source may not yet agree with the binder.
        let rendered: URL?
        if grid {
            rendered = SGStoredField.contentURL(on: artwork) as URL?
        } else {
            guard let image = SGStoredField.child(artwork, "imageView") else { return nil }
            rendered = SGStoredField.child(image, "previousURL") as? URL
        }
        guard let rendered, stock(rendered), let entity = entity(in: cell),
              let kind = SGStoredField.child(entity, "entityType"),
              Mirror(reflecting: kind).children.first?.label == "playlist",
              let info = SGStoredField.child(entity, "entityInfo"),
              let image = SGStoredField.child(info, "imageURI") as? URL, stock(image)
        else { return nil }
        return SGStoredField.child(info, "uri") as? URL
    }

    @objc(folderURIIn:)
    static func folderURI(in cell: UIView) -> String? {
        guard let entity = entity(in: cell),
              let kind = SGStoredField.child(entity, "entityType"),
              Mirror(reflecting: kind).children.first?.label == "folder",
              let info = SGStoredField.child(entity, "entityInfo"),
              let uri = SGStoredField.child(info, "uri") as? URL, SGValidFolderURI(uri.absoluteString)
        else { return nil }
        return uri.absoluteString
    }

    private static func windowItem(_ window: Any, at offset: Int) -> Any? {
        guard let range = SGStoredField.child(window, "range") as? ClosedRange<Int>,
              range.lowerBound >= 0, range.contains(offset),
              let items = SGStoredField.child(window, "items") as? any RandomAccessCollection
        else { return nil }
        return element(items, at: offset - range.lowerBound)
    }

    private static func entity(in view: UIView) -> Any? {
        guard let cell = view as? UICollectionViewCell else { return nil }
        var parent = cell.superview
        while let view = parent, !(view is UICollectionView) { parent = view.superview }
        guard let list = parent as? UICollectionView, let index = list.indexPath(for: cell),
              let source = list.dataSource else { return nil }
        let binder: Any
        let nested = String(describing: type(of: source)) == "YourLibraryReusableContentBinderCollectionInterface"
        if nested {
            // The interface stores its delegate weakly, outside SGStoredField's strong-only contract.
            guard let weakDelegate = Mirror(reflecting: source).children.first(where: { $0.label == "delegate" }),
                  let delegate = Mirror(reflecting: weakDelegate.value).children.first?.value else { return nil }
            binder = delegate
        } else { binder = source }
        guard let model = SGStoredField.child(binder, "model"),
              let current = Mirror(reflecting: model).children.first?.value else { return nil }
        if String(describing: type(of: source)) == "YourLibrarySearchContentViewBinder" {
            guard index.section == 0, let text = SGStoredField.child(current, "textFilter") as? String else { return nil }
            if text.isEmpty {
                guard let recent = SGStoredField.child(current, "recentItems") as? any RandomAccessCollection else { return nil }
                return element(recent, at: index.item)
            }
            guard let window = SGStoredField.child(current, "searchItems") else { return nil }
            return windowItem(window, at: index.item)
        }
        guard let content = nested ? current : SGStoredField.child(current, "content"),
              let sections = SGStoredField.child(content, "sections") as? any RandomAccessCollection,
              let section = element(sections, at: index.section),
              let window = SGStoredField.child(section, "items"),
              let item = windowItem(window, at: index.item),
              let entry = Mirror(reflecting: item).children.first, entry.label == "contentItem"
        else { return nil }
        return SGStoredField.child(entry.value, "data")
    }

    private static func element<C: RandomAccessCollection>(_ items: C, at offset: Int) -> Any? {
        guard offset >= 0 && offset < items.count else { return nil }
        return items[items.index(items.startIndex, offsetBy: offset)]
    }
}
