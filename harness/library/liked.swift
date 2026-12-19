import UIKit

private let stock = URL(string: "https://misc.scdn.co/liked-songs/liked-songs-640.png")
private let liked = URL(string: "spotify:playlist:0000000000000000000002")
private let custom = URL(string: "https://i.scdn.co/image/custom")

@objc(LibraryTile)
final class LibraryTile: UIView {
    final class EncoreImageView: UIImageView { var previousURL: URL? }
    enum Content { case url(URL) }
    let imageView = EncoreImageView()
    var content: Content?

    @objc(showStock:grid:)
    func showStock(_ isStock: Bool, grid: Bool) {
        let source = isStock ? stock : custom
        imageView.previousURL = grid ? nil : source
        content = grid ? source.map(Content.url) : nil
    }

    @objc(loadRaster:grid:)
    func load(_ image: UIImage, grid: Bool) {
        imageView.image = image
        imageView.frame = bounds
        addSubview(imageView)
        if !grid {
            let placeholder = UIImageView(image: image)
            placeholder.frame = CGRect(x: 16, y: 16, width: 32, height: 32)
            addSubview(placeholder)
        }
    }
}

@objc(LibraryBinder)
final class LibraryBinder: NSObject, UICollectionViewDataSource {
    struct Info {
        let name = "Liked Songs"
        let uri: URL?
        let imageURI: URL?
    }
    enum Kind { case playlist(Int), album(Int) }
    struct Entity { let entityType: Kind; let entityInfo: Info }
    enum Item {
        case contentItem(data: Entity), savedContentByArtistItem(data: Entity)

        static func playlist(_ uri: URL?, _ image: URL?) -> Self {
            .contentItem(data: Entity(entityType: .playlist(0), entityInfo: Info(uri: uri, imageURI: image)))
        }
    }
    struct Window {
        let items: [Item] = [
            .playlist(URL(string: "spotify:playlist:0000000000000000000001"), stock),
            .playlist(liked, custom),
            .playlist(liked, nil),
            .playlist(liked, URL(string: "https://example.org/liked-songs/liked-songs-640.png")),
            .playlist(URL(string: "spotify:list:liked-songs-artist:0000000000000000000001"), stock),
            .contentItem(data: Entity(entityType: .album(0), entityInfo: Info(uri: liked, imageURI: stock))),
            .savedContentByArtistItem(data: Entity(entityType: .playlist(0), entityInfo: Info(uri: liked, imageURI: stock))),
            .playlist(liked, stock)
        ]
        let range = 2...9
    }
    struct Section { let items = Window() }
    struct Content { let sections = [Section()] }
    struct Model { let content = Content() }
    let model: Model? = Model()

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 10 }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        collectionView.dequeueReusableCell(withReuseIdentifier: "binder", for: indexPath)
    }
}
