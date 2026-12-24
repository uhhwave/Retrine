import UIKit

enum LCR_Structure {
    struct TrackItem { let indexNumber: Int }
    struct Preview { let trackItem: TrackItem }
    case popularTrack(TrackItem)
    case popularTracksFooter(Preview)
    case footer(String)
    case albumRelease(String)
}

@objc(SGSongFixture)
final class SGSongFixture: UIView {
    struct Configuration { let props: Any }
    enum DisabledType { case active, dimmed }
    struct AlbumState { let disabledType: DisabledType }
    struct AlbumRow { let previousState: AlbumState? }
    struct ElementView { var elementUI: AlbumRow? }
    var elementView = ElementView()
    @objc func setDimmed(_ value: Bool) {
        elementView.elementUI = AlbumRow(previousState: AlbumState(disabledType: value ? .dimmed : .active))
    }
    struct Item {
        let url = URL(string: "spotify:track:0123456789012345678901")!
        let isEnabled: Bool
        let isPlayStatePlayable: Bool?
    }
    struct Playlist { let item: Item }
    @objc func setPlaylistEnabled(_ value: Bool) {
        elementConfiguration = Configuration(props: Playlist(item: Item(isEnabled: value, isPlayStatePlayable: nil)))
    }
    struct Search { let uri: URL }
    struct FirstStepRowElement {
        struct Props { let entity: Search }
    }
    var elementConfiguration = Configuration(props: LCR_Structure.albumRelease("album"))

    @objc(setRank:preview:)
    func setRank(_ rank: Int, preview: Bool) {
        let track = LCR_Structure.TrackItem(indexNumber: rank)
        let model = preview ? LCR_Structure.popularTracksFooter(.init(trackItem: track)) : .popularTrack(track)
        elementConfiguration = Configuration(props: model)
    }
    @objc func setFooter() { elementConfiguration = Configuration(props: LCR_Structure.footer("less")) }
    @objc func setSearch() {
        elementConfiguration = Configuration(props: Search(uri: URL(string: "spotify:track:0123456789012345678901")!))
    }
    @objc func setSearchEntity() {
        let track = Search(uri: URL(string: "spotify:track:1111111111111111111111?context=search")!)
        elementConfiguration = Configuration(props: FirstStepRowElement.Props(entity: track))
    }
}

@objc(SGSwipeFixture)
final class SGSwipeFixture: UIView {
    @objc let contentView = UIControl()
}

class LayoutFixture: UIView {
    @objc var subtitleView: UIView?
    @objc var trailingSlotContainerView: UIView?
}

@objc(SGListRowFixture)
final class SGListRowFixture: LayoutFixture {}
