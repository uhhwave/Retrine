import Foundation

private struct Action { let data: Any? }
private enum Item { case action(Action), navigation(URL) }
private final class Binder: NSObject {
    var priorityItems: [Item] = []
    var listItems: [Item] = []
}
private protocol ViewCoordinator {}
private final class Coordinator: ViewCoordinator { var tableBinder: Binder? }
private final class Sheet: NSObject {
    let viewCoordinator: ViewCoordinator
    init(_ coordinator: Coordinator) { viewCoordinator = coordinator }
}
private final class TrackCreditsContextMenuAction: NSObject {
    let trackUri: URL
    init(_ uri: URL) { trackUri = uri }
}
private final class ACUAddToPlaylistAction: NSObject {
    let entityURL: URL
    init(_ uri: URL) { entityURL = uri }
}
@objc(SPTContextMenuTaskAction)
private final class TaskAction: NSObject {
    @objc var resolvedAction: NSObject?
}
private final class Track: NSObject {
    @objc let URI: String
    @objc let metadata = ["album_title": "Record", "title": "Track", "artist_name": "A • B", "artist_name:1": "C"]
    init(_ uri: String) { URI = uri }
}
private final class PlayNextAction: NSObject {
    let track: Track
    init(_ uri: String) { track = Track(uri) }
}

private func check(_ passed: Bool, _ name: String) {
    if !passed { print("FAILED: \(name)"); exit(1) }
}

@main
struct Check {
    static func main() {
        let uri = "spotify:track:0VjIjW4GlUZAMYd2vXMi3b"
        guard let url = URL(string: uri) else { exit(1) }
        let coordinator = Coordinator(), binder = Binder(), task = TaskAction()
        let sheet = Sheet(coordinator)
        check(SGSongMenuModel.model(sheet) == nil, "loading sheet")
        coordinator.tableBinder = binder
        binder.listItems = [.navigation(url), .action(Action(data: nil))]
        check(SGSongMenuModel.model(sheet) == nil, "navigation destinations are not menu targets")
        binder.listItems.append(.action(Action(data: TrackCreditsContextMenuAction(url))))
        check(SGSongMenuModel.model(sheet)?.uri == uri, "direct credits action without presenter")
        task.resolvedAction = ACUAddToPlaylistAction(url)
        binder.listItems = [.action(Action(data: task))]
        check(SGSongMenuModel.model(sheet)?.uri == uri, "resolved playlist task")
        SGSongMenuModel.record([task], uri: uri + "?context=spotify:playlist:37i9dQZF1F5p3rmiWPIYgZ&rowId=abc",
                               album: "After Hours", title: "Blinding Lights", artist: "The Weeknd")
        binder.listItems.append(.action(Action(data: TrackCreditsContextMenuAction(url))))
        let playlist = SGSongMenuModel.model(sheet)
        check(playlist?.uri == uri && playlist?.album == "After Hours", "bare credits and contextual task share the album")
        check(playlist?.trackTitle == "Blinding Lights" && playlist?.artist == "The Weeknd", "credits preserve the presenter track")
        binder.listItems = []
        binder.priorityItems = [.action(Action(data: PlayNextAction(uri + "#queue")))]
        let queue = SGSongMenuModel.model(sheet)
        check(queue?.uri == uri && queue?.album == "Record", "queue item carries its own album")
        check(queue?.trackTitle == "Track" && queue?.artist == "A • B, C", "queue track carries every credit separately")
        SGSongMenuModel.record([task], uri: uri, album: "Record", title: "Track", artist: "A • B")
        task.resolvedAction = PlayNextAction(uri)
        binder.priorityItems = [.action(Action(data: task))]
        check(SGSongMenuModel.model(sheet)?.artist == "A • B, C", "resolved queue credits enrich a lead-only presenter")
        task.resolvedAction = nil
        SGSongMenuModel.record([task], uri: uri, album: nil, title: "Track", artist: "A • B, C")
        SGSongMenuModel.record([task], uri: uri, album: nil, title: "Track", artist: nil)
        let header = SGSongMenuModel.model(sheet)
        check(header?.album == "Record" && header?.artist == "A • B, C", "header presenter preserves track details")
        let otherURI = "spotify:playlist:0000000000000000000002"
        guard let other = URL(string: otherURI + "?track=" + uri) else { exit(1) }
        binder.listItems = [.action(Action(data: ACUAddToPlaylistAction(other)))]
        check(SGSongMenuModel.model(sheet) == nil, "mixed targets")
        binder.priorityItems = []
        check(SGSongMenuModel.model(sheet)?.uri == otherURI, "reused sheet keeps non-track identity")
        print("song sheet model: passed")
    }
}
