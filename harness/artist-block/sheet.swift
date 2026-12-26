import Foundation

private struct Action { let data: NSObject }
private enum Item { case action(Action) }
private final class Binder: NSObject {
    var priorityItems: [Item] = []
    var listItems: [Item] = []
}
private final class Coordinator: NSObject { var tableBinder: Binder? }
private final class Sheet: NSObject { let viewCoordinator = Coordinator() }
private class Follow: NSObject {
    let entityUri: URL
    init(_ uri: URL) { entityUri = uri }
}
private final class CollectionFollowAction: Follow {}
private final class ACUAlbumCollectionAction: NSObject {
    let albumURL: URL
    init(_ uri: URL) { albumURL = uri }
}
private final class ATPAddToPlaylistAction: NSObject {
    let url: URL
    init(_ uri: URL) { url = uri }
}
@objc(SPTContextMenuTaskAction)
private final class Task: NSObject { @objc var action: NSObject? }

@main
struct StatsMenuCheck {
    private static func fail(_ reason: String) -> Never {
        print("[harness] FAIL stats menu: \(reason)")
        exit(1)
    }

    static func main() {
        let sheet = Sheet(), binder = Binder(), task = Task()
        sheet.viewCoordinator.tableBinder = binder
        guard let artist = URL(string: "spotify:artist:0000000000000000000001"),
              let album = URL(string: "spotify:album:0000000000000000000002") else { fail("invalid fixture URI") }
        task.action = CollectionFollowAction(artist)
        binder.priorityItems = [.action(Action(data: task))]
        guard SGSongMenuModel.model(sheet)?.uri == artist.absoluteString else { fail("inherited follow subject") }
        binder.listItems = [.action(Action(data: ACUAlbumCollectionAction(album)))]
        guard SGSongMenuModel.model(sheet) == nil else { fail("disagreeing subjects") }
        binder.priorityItems = [.action(Action(data: ATPAddToPlaylistAction(album)))]
        guard SGSongMenuModel.model(sheet)?.uri == album.absoluteString else { fail("album subject") }
        print("stats album and artist menu subjects: passed")
    }
}
