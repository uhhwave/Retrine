import UIKit

private enum SectionBelowPluginIdentifier {
    case listExtenderHeader, listExtenderPromptSuggestions, listExtenderTracks, listExtenderRefresh
}

private enum FTPSnapshotSection: Hashable {
    case header, itemList
    case afterItemListSection(SectionBelowPluginIdentifier)
}

@objc(PlaylistFixture)
final class PlaylistFixture: NSObject {
    @MainActor @objc(populate:tracks:prompts:)
    static func populate(_ list: UICollectionView, tracks: Int, prompts: Bool) -> NSObject {
        let source = UICollectionViewDiffableDataSource<FTPSnapshotSection, Int>(collectionView: list) {
            list, path, _ in list.dequeueReusableCell(withReuseIdentifier: "row", for: path)
        }
        var snapshot = NSDiffableDataSourceSnapshot<FTPSnapshotSection, Int>()
        snapshot.appendSections([.header])
        snapshot.appendItems([-1])
        snapshot.appendSections([.itemList])
        snapshot.appendItems(Array(0..<tracks))
        var plugins: [SectionBelowPluginIdentifier] = [.listExtenderHeader, .listExtenderTracks, .listExtenderRefresh]
        if prompts { plugins.insert(.listExtenderPromptSuggestions, at: 1) }
        for plugin in plugins {
            snapshot.appendSections([.afterItemListSection(plugin)])
            let start = snapshot.numberOfItems
            snapshot.appendItems(Array(start..<(start + (plugin == .listExtenderTracks ? 6 : 1))))
        }
        source.applySnapshotUsingReloadData(snapshot)
        return source
    }
}
