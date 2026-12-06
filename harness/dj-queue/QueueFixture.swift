import UIKit

private enum PrivateFixtureSection: Hashable { case tracks }

private typealias Diffable = UITableViewDiffableDataSource<PrivateFixtureSection, String>
@MainActor private final class StationarySource: Diffable {}
@MainActor private final class MoveOnlySource: Diffable {
    override func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to: IndexPath) {}
}

@MainActor private final class FixtureSource: UITableViewDiffableDataSource<PrivateFixtureSection, String> {
    @objc var nativeMoves = 0
    @objc var permissions = 0
    @objc var denyMoves = false
    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        permissions += 1
        return !denyMoves
    }
    override func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to: IndexPath) {
        nativeMoves += 1
    }
}

@objc(SGDJFixture) @MainActor public final class DJFixture: NSObject {
    @objc public static func source(for table: UITableView) -> NSObject {
        FixtureSource(tableView: table) { _, _, _ in UITableViewCell() }
    }
    @objc public static func moveOnly(for table: UITableView) -> NSObject {
        MoveOnlySource(tableView: table) { _, _, _ in UITableViewCell() }
    }
    @objc public static func stationary(for table: UITableView) -> NSObject {
        StationarySource(tableView: table) { _, _, _ in UITableViewCell() }
    }
    @objc public static func show(_ ids: [String], on source: NSObject) {
        var model = NSDiffableDataSourceSnapshot<PrivateFixtureSection, String>()
        model.appendSections([.tracks])
        model.appendItems(ids)
        (source as! Diffable).applySnapshotUsingReloadData(model)
    }
}
