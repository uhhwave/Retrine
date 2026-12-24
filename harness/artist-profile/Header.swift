import UIKit

enum StatsDetailsArtistElement {
    struct Props {
        let uri: URL
        let isBlurred: Bool
    }
}

struct TopArtist {
    struct Artist { let uri: URL }
    let artist: Artist
}

enum StatsDetailsV2TopArtistElement {
    struct Props { let topArtist: TopArtist }
}

enum StatsDetailsTopArtistElement {
    struct Props { let topArtist: TopArtist }
}

enum StatsDetailsSocialTopArtistElement {
    struct SocialTopArtist { let topArtist: TopArtist }
    struct Props {
        let socialTopArtist: SocialTopArtist
        let isPlaceholder: Bool
    }
}

struct StatsConfiguration<Props>: UIContentConfiguration {
    let props: Props
    func makeContentView() -> UIView & UIContentView { ElementContentView(self) }
    func updated(for state: UIConfigurationState) -> Self { self }
}

final class ElementContentView<Props>: UIView, UIContentView {
    var elementConfiguration: StatsConfiguration<Props>
    var configuration: UIContentConfiguration {
        get { elementConfiguration }
        set { elementConfiguration = newValue as! StatsConfiguration<Props> }
    }
    init(_ configuration: StatsConfiguration<Props>) {
        elementConfiguration = configuration
        super.init(frame: .zero)
        addSubview(UIView())
    }
    required init?(coder: NSCoder) { nil }
}

@objc(ProfileStats)
final class ProfileStats: NSObject {
    @objc(topArtistCells:uri:)
    static func topArtistCells(_ frame: CGRect, uri: URL) -> [UICollectionViewCell] {
        let top = TopArtist(artist: .init(uri: uri))
        let configurations: [UIContentConfiguration] = [
            StatsConfiguration(props: StatsDetailsV2TopArtistElement.Props(topArtist: top)),
            StatsConfiguration(props: StatsDetailsTopArtistElement.Props(topArtist: top)),
            StatsConfiguration(props: StatsDetailsSocialTopArtistElement.Props(
                socialTopArtist: .init(topArtist: top), isPlaceholder: false))
        ]
        return configurations.map {
            let cell = UICollectionViewCell(frame: frame)
            cell.contentConfiguration = $0
            return cell
        }
    }

    @objc(configurePlaceholder:uri:)
    static func configurePlaceholder(_ cell: UICollectionViewCell, uri: URL) {
        let top = TopArtist(artist: .init(uri: uri))
        cell.contentConfiguration = StatsConfiguration(props: StatsDetailsSocialTopArtistElement.Props(
            socialTopArtist: .init(topArtist: top), isPlaceholder: true))
        cell.setNeedsLayout()
        cell.layoutIfNeeded()
    }

    @objc(configure:uri:blurred:)
    static func configure(_ cell: UICollectionViewCell, uri: URL, blurred: Bool) {
        cell.contentConfiguration = StatsConfiguration(props: StatsDetailsArtistElement.Props(uri: uri, isBlurred: blurred))
        cell.setNeedsLayout()
        cell.layoutIfNeeded()
    }
}

@objc(ProfileEncoreImageView)
final class ProfileEncoreImageView: UIImageView {
    var previousURL: URL?
}

@objc(ProfileImageHolder)
final class ProfileImageHolder: UIView {
    enum Content { case url(URL) }
    var content: Content?
    var previousLoadedURL: URL?
    let imageView = ProfileEncoreImageView()

    @objc func displayRow(_ url: URL) {
        imageView.previousURL = url
    }

    @objc var bitmap: UIImageView { imageView }

    @objc func display(_ url: URL, loaded: URL?) {
        content = .url(url)
        previousLoadedURL = loaded
    }
}

@objc(ProfileHeader)
final class ProfileHeader: UIView {
    var uri: URL?
    @objc func selectArtist(_ value: String?) {
        uri = value.flatMap { URL(string: $0) }
    }
}
