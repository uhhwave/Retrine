import UIKit

@objc(ProfileHeader)
final class ProfileHeader: UIView {
    var uri: URL?
    @objc func selectArtist(_ value: String?) {
        uri = value.flatMap { URL(string: $0) }
    }
}
