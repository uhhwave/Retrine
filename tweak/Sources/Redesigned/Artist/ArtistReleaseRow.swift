// The album a row of an artist's release lists is, from the props Element_List's cell renders: the 9.2.2 and 9.2.4
// binaries' reflection metadata name, for the artist page's list, CreatorPages_CreatorPageImpl.LCR_Structure with
// .albumRelease / .albumDownloadedRelease, each an item whose albumUri is a URL; for its Show all page,
// CreatorPages_ReleasesPageImpl.ReleasesPageItem with .releaseRow / .releaseRowWithAlbumV4, each an item whose uri is
// a URL. The cell's contentView itself is an Element_UIKit.ElementContentView holding them as elementConfiguration.props.
// Any other model, case or shape -- 9.1.90 has none of these types -- is no release. Main thread only.
import UIKit

@objc(SGRArtistReleaseRow)
final class SGRArtistReleaseRow: NSObject {
    private static let releaseFields = [
        "CreatorPages_CreatorPageImpl.LCR_Structure": ["albumRelease": "albumUri", "albumDownloadedRelease": "albumUri"],
        "CreatorPages_ReleasesPageImpl.ReleasesPageItem": ["releaseRow": "uri", "releaseRowWithAlbumV4": "uri"],
    ]

    @objc(rowOf:)
    static func row(of content: UIView) -> Any? {
        guard let configuration = SGStoredField.child(content, "elementConfiguration") else { return nil }
        return row(configuration)
    }

    @objc(shapeOf:)
    static func shape(of content: UIView) -> String? {
        guard let configuration = SGStoredField.child(content, "elementConfiguration"),
              let props = SGStoredField.child(configuration, "props") else { return nil }
        let mirror = Mirror(reflecting: props)
        let label = mirror.displayStyle == .enum ? mirror.children.first?.label : nil
        return "\(String(reflecting: type(of: props))) case=\(label ?? "-")"
    }

    private static func row(_ configuration: Any, includeTitle: Bool = false) -> Any? {
        guard let props = SGStoredField.child(configuration, "props") else { return nil }
        let model = String(reflecting: type(of: props))
        guard let fields = releaseFields[model] else { return nil }
        let structure = Mirror(reflecting: props)
        guard structure.displayStyle == .enum, let item = structure.children.first, let label = item.label else { return nil }
        if model == "CreatorPages_ReleasesPageImpl.ReleasesPageItem", label == "titleRow" {
            if includeTitle, let title = SGStoredField.child(item.value, "title") as? String { return title }
            return NSNull()
        }
        guard let field = fields[label], let url = SGStoredField.child(item.value, field) as? URL else { return nil }
        return url.absoluteString
    }

    // Sizing needs only a heading marker. Projection also needs the title when Latest isn't repeated below.
    @objc(rowsIn:controller:)
    static func rows(in list: UICollectionView?, controller: UIViewController?) -> [IndexPath: Any]? {
        func field(_ value: Any, _ key: String) -> Any? {
            guard let stored = SGStoredField.child(value, key) else { return nil }
            let mirror = Mirror(reflecting: stored)
            return mirror.displayStyle == .optional ? mirror.children.first?.value : stored
        }
        // Only cell sizing needs UIKit's index paths. A hidden collection can still
        // report the previous counts after Element_List has replaced its snapshot.
        guard let owner = controller ?? list?.superview as UIResponder?,
              let renderer = field(owner, controller == nil ? "renderer" : "collectionViewRenderer"),
              let data = field(renderer, "contentDataSource"),
              let snapshot = field(data, "contentSnapshot"),
              let items = field(snapshot, "items") as? [AnyHashable: Any],
              let sections = field(snapshot, "sections") as? [Any],
              list == nil || sections.count == list?.numberOfSections else { return nil }
        var result: [IndexPath: Any] = [:]
        for (section, group) in sections.enumerated() {
            guard let ids = field(group, "items") as? [AnyHashable],
                  list == nil || ids.count == list?.numberOfItems(inSection: section) else { return nil }
            for (index, key) in ids.enumerated() {
                guard let entry = items[key], let item = SGStoredField.child(entry, "item"),
                      let configuration = SGStoredField.child(item, "configuration") else { return nil }
                result[IndexPath(item: index, section: section)] = row(configuration, includeTitle: list == nil)
            }
        }
        return result
    }
}
