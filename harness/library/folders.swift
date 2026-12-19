import UIKit

private let a = URL(string: "spotify:user:alice:folder:0123456789abcdef")!
private let b = URL(string: "spotify:user:bob:folder:0123456789abcdef")!
private enum Kind { case folder(Int), playlist(Int) }
private struct Info {
    let uri: URL?
    let name = "Road trips"
}
private struct Entity {
    let entityType: Kind
    let entityInfo: Info
    init(_ uri: URL?, _ type: Kind = .folder(1)) {
        entityType = type
        entityInfo = Info(uri: uri)
    }
}
private enum Item { case contentItem(data: Entity) }
private struct Window<T> {
    let items: [T]
    let range: ClosedRange<Int>
}
private struct Section {
    let id: String
    let items = Window(items: [Entity(a), Entity(b), Entity(a, .playlist(1)), Entity(nil),
                               Entity(URL(string: "spotify:user:alice:folder:0123456789abcdeF"))]
        .map { Item.contentItem(data: $0) }, range: 2...6)
}
private class Source: NSObject, UICollectionViewDataSource {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 0 }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        UICollectionViewCell()
    }
}
private class YourLibraryContentViewBinder: Source {
    struct Content {
        let sections = ["yourLibraryPinnedGrid", "yourLibraryPinnedList", "yourLibraryContent"].map { Section(id: $0) }
    }
    struct Model { let content = Content() }
    let model: Model? = Model()
}
private class YourLibraryReusableContentViewBinder {
    struct FolderModel {
        let sections = [Section(id: "content")]
        let parentFolderUri = b
    }
    let model: FolderModel? = FolderModel()
}
private class YourLibraryReusableContentBinderCollectionInterface: Source {
    weak var delegate: YourLibraryReusableContentViewBinder?
}
private class YourLibrarySearchContentViewBinder: Source {
    struct Model {
        let textFilter: String
        let searchItems = Window(items: [Entity(a)], range: 2...2)
        let recentItems = [Entity(b)]
    }
    var model: Model?
}
private final class YourLibraryMoveToFolderSubmenuAction: NSObject {
    let itemUri: URL
    let parentFolderUri = b
    init(_ uri: URL) { itemUri = uri }
}
private final class ContextData: NSObject { let entity = Entity(b) }
private struct Action { let data: Any? }
private enum Row { case action(Action) }
private class Binder {
    var listItems: [Row] = []
    let priorityItems: [Row] = []
}
private class Coordinator { let tableBinder: Binder? = Binder() }
@objc(FolderFixture)
final class FolderFixture: UIViewController {
    private let nested = YourLibraryReusableContentViewBinder()
    private let viewCoordinator = Coordinator()
    @objc func setRows(_ mode: Int) {
        let row = Row.action(Action(data: YourLibraryMoveToFolderSubmenuAction(a)))
        let context = Row.action(Action(data: ContextData()))
        let bad = Row.action(Action(data: YourLibraryMoveToFolderSubmenuAction(URL(string: "spotify:folder:0123456789abcdef")!)))
        viewCoordinator.tableBinder?.listItems = [[row], [context], [bad], [row, context]][mode]
    }
    @objc func source(_ mode: Int) -> UICollectionViewDataSource {
        switch mode {
        case 0: return YourLibraryContentViewBinder()
        case 1, 2:
            let source = YourLibraryReusableContentBinderCollectionInterface()
            if mode == 1 { source.delegate = nested }
            return source
        default:
            let search = YourLibrarySearchContentViewBinder()
            search.model = .init(textFilter: mode == 3 ? "Road" : "")
            return search
        }
    }
}
