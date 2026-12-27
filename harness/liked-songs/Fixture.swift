import UIKit

private enum SectionItemIdentifier: Hashable {
    case playlistTrack(track: URL, rowId: String)
    case sectionElement(id: String, position: Int)
}

private enum PlaylistSection: Hashable {
    case itemList
    case afterItemListSection(String)
}

private struct Sections {
    let allIdentifiers: [SectionItemIdentifier]
}

private final class Coordinator {
    let currentSections: Sections?
    init(_ urls: [URL]) {
        let rows = urls.enumerated().map { SectionItemIdentifier.playlistTrack(track: $0.element, rowId: String($0.offset)) }
        currentSections = Sections(allIdentifiers: [.sectionElement(id: "header", position: 0)] + rows +
                                    [.sectionElement(id: "spotify:track:9999999999999999999999", position: 1)])
    }
}

@objc(PlaylistPageFixture)
final class PlaylistPageFixture: UIViewController {
    private let cellProviderCoordinator: Coordinator
    private let playlistViewModel: NSObject
    @objc var searchTextField: UITextField?

    @objc(initWithModel:urls:)
    init(model: NSObject, urls: [URL]) {
        cellProviderCoordinator = Coordinator(urls)
        playlistViewModel = model
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { return nil }

    @MainActor @objc(dataSourceFor:)
    func dataSource(for list: UICollectionView) -> NSObject {
        list.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "row")
        let source = UICollectionViewDiffableDataSource<PlaylistSection, SectionItemIdentifier>(collectionView: list) { list, path, identifier in
            let cell = list.dequeueReusableCell(withReuseIdentifier: "row", for: path)
            if case .playlistTrack(let url, _) = identifier {
                cell.accessibilityIdentifier = "Playlist.ItemCell"
                cell.contentView.accessibilityIdentifier = "Components.UI.ContextMenuButton-" + url.absoluteString.split(separator: ":").last!
            }
            return cell
        }
        var snapshot = NSDiffableDataSourceSnapshot<PlaylistSection, SectionItemIdentifier>()
        snapshot.appendSections([.itemList])
        snapshot.appendItems(cellProviderCoordinator.currentSections!.allIdentifiers)
        snapshot.appendSections([.afterItemListSection("listExtenderTracks")])
        snapshot.appendItems([.playlistTrack(track: URL(string: "spotify:track:9999999999999999999999")!, rowId: "suggestion")])
        source.applySnapshotUsingReloadData(snapshot)
        return source
    }
}

private struct Track {
    struct Credit { let name: String }
    let url: URL
    let isRecommendation: Bool
    var name = "Zéro"
    var artists = [Credit(name: "Café")]
    var albumName = "Rêve"
    let contextURL = URL(string: "spotify:artist:fixture")!
}

private struct Model {
    struct Button { let isShuffling = false }
    struct State { let list = "playing" }
    let playButtonState = Button()
    let playState = State()
    let tracks: [Track]
}

@objc(_TtC27CollectionArtist_ArtistImpl31CollectionArtistTableViewBinder)
final class LikedFixture: NSObject {
    @objc let playlistURL = URL(string: "spotify:collection:tracks")!
    @objc let formatListType = "liked"
    private let model: Model?
    private let items: [Track]

    @objc(initWithURLs:)
    init(urls: [URL]) {
        items = urls.enumerated().map { i, url in
            i == 0 ? Track(url: url, isRecommendation: false) :
                Track(url: url, isRecommendation: false, name: "새 노래", artists: [.init(name: "한글".decomposedStringWithCanonicalMapping)], albumName: "밤 Echo")
        } +
            [Track(url: URL(string: "spotify:track:9999999999999999999999")!, isRecommendation: true)]
        model = Model(tracks: Array(items.dropLast()))
    }
}

@objc(SectionFixture)
final class SectionFixture: NSObject {
    private struct Section { let items: [Any] }
    private let sections: [Section]

    @objc(initWithURLs:)
    init(urls: [URL]) {
        let tracks = urls.map { Track(url: $0, isRecommendation: false) }
        sections = [Section(items: ["header"]), Section(items: Array(tracks.prefix(2))),
                    Section(items: [Track(url: URL(string: "spotify:track:9999999999999999999999")!,
                                          isRecommendation: true), "separator"] + Array(tracks.dropFirst(2)))]
    }
}
