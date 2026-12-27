import UIKit

private enum Heading {
    case withText(text: String)
}
private struct Shelf {
    let heading: Heading?
    var sectionID: String?
}
private enum Props {
    case shortcuts([Int])
    case shelf(Shelf)
    case musicPreview(Shelf)
    case fullBleedBanner(FullBleedBannerData)
    case animationBanner(AnimationBannerData)
}
private struct FullBleedBannerData { let sectionID: String }
private enum BannerType { case newMusicFriday }
private struct AnimationBannerData { let sectionID: String; let type: BannerType }
private struct Configuration {
    let props: Props
}
private struct Item {
    let configuration: Configuration
}
private struct Entry {
    let item: Item
}
private struct Section {
    let items: [Int]
}
private struct ContentSnapshot {
    let sections: [Section]
    let items: [Int: Entry]
    let dataSourceSnapshot: NSDiffableDataSourceSnapshot<Int, Int>
}
private final class ContentDataSource: NSObject {
    var contentSnapshot = ContentSnapshot(sections: [], items: [:], dataSourceSnapshot: .init())
    var previousContentSnapshot: ContentSnapshot?
}
private final class Renderer: NSObject {
    let contentDataSource = ContentDataSource()
}

@objc(ShelfFeedGeneration)
final class ShelfFeedGeneration: NSObject {
    fileprivate let model: ContentSnapshot
    @objc var snapshot: NSDiffableDataSourceSnapshotReference {
        model.dataSourceSnapshot as NSDiffableDataSourceSnapshotReference
    }
    fileprivate init(_ model: ContentSnapshot) { self.model = model }
}

@MainActor @objc(ShelfSwiftSource)
final class ShelfSwiftSource: NSObject {
    private let source: UICollectionViewDiffableDataSource<Int, Int>

    @objc(initWithList:provider:)
    init(list: UICollectionView, provider: @escaping (UICollectionView, IndexPath, NSNumber) -> UICollectionViewCell) {
        source = UICollectionViewDiffableDataSource<Int, Int>(collectionView: list) { list, path, item in
            provider(list, path, NSNumber(value: item))
        }
    }

    @objc(apply:completion:)
    func apply(_ generation: ShelfFeedGeneration, completion: @escaping () -> Void) {
        source.apply(generation.model.dataSourceSnapshot, animatingDifferences: false, completion: completion)
    }

    @objc var numberOfItems: Int { source.snapshot().numberOfItems }
}

// Only Spotify's model is a fixture. HomeFeed's ivar traversal, Swift reflection, enum and heading
// extraction are compiled unchanged into the executable, alongside UIKit's real diffable source.
@objc(ShelfFeedFixture)
final class ShelfFeedFixture: NSObject {
    @objc static func renderer() -> NSObject { Renderer() }

    @objc static func readsOnlySectionHeads() -> Bool {
        final class Key: Hashable {
            var touched = false
            static func == (lhs: Key, rhs: Key) -> Bool { lhs === rhs }
            func hash(into hasher: inout Hasher) {
                touched = true
                hasher.combine(ObjectIdentifier(self))
            }
        }
        struct Snapshot {
            let items: [Key: Entry]
            let sections: [Section] = []
        }
        final class Source: NSObject {
            let contentSnapshot: Snapshot
            init(_ items: [Key: Entry]) { contentSnapshot = Snapshot(items: items) }
        }
        final class PageRenderer: NSObject {
            let contentDataSource: Source
            init(_ items: [Key: Entry]) { contentDataSource = Source(items) }
        }
        final class Page: NSObject {
            let collectionViewRenderer: PageRenderer
            init(_ items: [Key: Entry]) { collectionViewRenderer = PageRenderer(items) }
        }
        let first = Key(), other = Key()
        let entry = Entry(item: Item(configuration: Configuration(props: .shortcuts([]))))
        let page = Page([first: entry, other: entry])
        other.touched = false
        let sections = SGRHomeFeed.sections(of: page, items: [first] as NSArray, generation: nil, awaitingGeneration: nil)
        return (sections?.firstObject as? NSArray)?.firstObject as? String == "shortcuts" && !other.touched
    }

    @objc static func rejectsScalarRenderer() -> Bool {
        final class ChangedPage: NSObject {
            let collectionViewRenderer: UInt
            init(_ renderer: Renderer) {
                collectionViewRenderer = UInt(bitPattern: Unmanaged.passUnretained(renderer).toOpaque())
            }
        }
        // Use bits of a live renderer so an unchecked read returns a snapshot, not a crash.
        let renderer = Renderer()
        return withExtendedLifetime(renderer) {
            SGRHomeFeed.sections(of: ChangedPage(renderer)) == nil
        }
    }

    @objc(generation:)
    static func generation(_ phase: Int) -> ShelfFeedGeneration {
        let ids = Array(0..<12)
        let props: Props = phase == 1 || phase == 4 ? .musicPreview(Shelf(heading: nil)) : .shelf(Shelf(
            heading: .withText(text: phase == 0 ? "Hidden shelf" : "Visible shelf")))
        var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
        var order = phase == 2 ? Array(ids.reversed()) : ids
        if phase == 5 { order.swapAt(0, 1) }
        for id in order {
            snapshot.appendSections([id])
            snapshot.appendItems(phase == 4 ? [id, id + ids.count] : [id], toSection: id)
        }
        return ShelfFeedGeneration(ContentSnapshot(
            sections: ids.map { Section(items: snapshot.itemIdentifiers(inSection: $0)) },
            items: Dictionary(uniqueKeysWithValues: snapshot.itemIdentifiers.map {
                var itemProps = phase == 2 && $0 % 2 == 0
                    ? Props.shelf(Shelf(heading: .withText(text: "Hidden shelf"))) : props
                if phase == 2 && $0 == order.first { itemProps = .shortcuts([1, 2]) }
                if phase == 3 || phase == 5 {
                    switch $0 {
                    case 0: itemProps = .fullBleedBanner(.init(sectionID: phase == 5 ? "campaign-b" : "campaign-a"))
                    case 1: itemProps = phase == 5 ? .shelf(.init(heading: .withText(text: "Hidden shelf"))) : .fullBleedBanner(.init(sectionID: "campaign-b"))
                    case 2: itemProps = .animationBanner(.init(sectionID: "campaign-b", type: .newMusicFriday))
                    case 3: itemProps = .shelf(.init(heading: .withText(text: "Visible shelf"), sectionID: "campaign-b"))
                    default: break
                    }
                }
                return ($0, Entry(item: Item(configuration: Configuration(props: itemProps))))
            }), dataSourceSnapshot: snapshot))
    }

    @objc(publish:renderer:)
    static func publish(_ generation: ShelfFeedGeneration, renderer: NSObject) {
        let source = (renderer as! Renderer).contentDataSource
        source.previousContentSnapshot = source.contentSnapshot
        source.contentSnapshot = generation.model
    }
}
