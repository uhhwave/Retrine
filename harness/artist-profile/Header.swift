import UIKit

@objc(ProfileImageHolder)
final class ProfileImageHolder: UIView {
    enum Content { case url(URL) }
    var content: Content?
    var previousLoadedURL: URL?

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
