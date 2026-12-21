import UIKit

enum StatsDetailsArtistElement {
    struct Props {
        let uri: URL
        let isBlurred: Bool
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
