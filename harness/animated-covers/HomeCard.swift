import UIKit

@objc(CoverFixtureSimpleCard)
final class CoverFixtureSimpleCard: UIView {
    private struct Props {
        let uri: URL
        let title: Title
    }
    private struct Title { let text: String }
    private struct Runtime { let props: Props }
    private let runtime: Runtime

    @objc(initWithAlbum:title:)
    init(album: URL, title: String) {
        runtime = Runtime(props: Props(uri: album, title: Title(text: title)))
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { return nil }
}
