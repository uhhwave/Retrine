import UIKit

@MainActor private protocol PlaylistSections {
    func isExtender(_ index: Int) -> Bool
}

extension UICollectionViewDiffableDataSource: PlaylistSections {
    fileprivate func isExtender(_ index: Int) -> Bool {
        // FTP 9.2.6: FTPSnapshotSection.afterItemListSection(SectionBelowPluginIdentifier).
        guard let section = sectionIdentifier(for: index),
              let plugin = Mirror(reflecting: section).descendant("afterItemListSection") else { return false }
        switch String(describing: plugin) {
        case "listExtenderHeader", "listExtenderPromptSuggestions", "listExtenderTracks", "listExtenderRefresh":
            return true
        default:
            return false
        }
    }
}

@objc(SGRPlaylistRecommendations)
final class SGRPlaylistRecommendations: NSObject {
    @MainActor @objc(isExtender:inList:)
    static func isExtender(_ index: Int, in list: UICollectionView) -> Bool {
        (list.dataSource as? PlaylistSections)?.isExtender(index) == true
    }
}
