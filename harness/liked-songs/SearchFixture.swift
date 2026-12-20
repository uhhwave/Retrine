import UIKit

struct EntityElementProps<Entity> {
    let uri: URL
    let entity: Entity
}

struct MainSERPListContentItemData<ID, Props> {
    let id: ID
    let props: Props
    let renderingMetadata = "fixture"
}

enum MainSERPListContentStructure {
    struct Track { let uri: URL }
    typealias Item = MainSERPListContentItemData<String, EntityElementProps<Track>>
    case track(Item)
    case album(Item)
    case audioEpisode(Item)
    case trackVersions(Item)
}

@objc(SGMainSERPFixture)
final class SGMainSERPFixture: UIView {
    struct Configuration { let props: MainSERPListContentStructure }
    private static let item = MainSERPListContentStructure.Item(
        id: "item", props: EntityElementProps(uri: URL(string: "spotify:search:query")!,
            entity: .init(uri: URL(string: "spotify:track:2222222222222222222222")!)))
    var elementConfiguration = Configuration(props: .track(item))

    // Keep a playable track inside each container to ensure only the outer case authorizes a row.
    @objc func setAlbum() { elementConfiguration = Configuration(props: .album(Self.item)) }
    @objc func setEpisode() { elementConfiguration = Configuration(props: .audioEpisode(Self.item)) }
    @objc func setVersions() { elementConfiguration = Configuration(props: .trackVersions(Self.item)) }
}
