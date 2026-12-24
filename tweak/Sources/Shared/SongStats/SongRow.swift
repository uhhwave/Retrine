import UIKit

@objc(SGSongRow)
final class SGSongRow: NSObject {
    private static func props(_ content: UIView) -> Any? {
        guard let configuration = SGStoredField.child(content, "elementConfiguration") else { return nil }
        return SGStoredField.child(configuration, "props")
    }

    @objc(albumTrackDisabled:)
    static func albumTrackDisabled(_ content: UIView) -> Bool {
        guard let element = SGStoredField.child(content, "elementView"),
              let ui = SGStoredField.child(element, "elementUI"),
              let row = Mirror(reflecting: ui).children.first?.value,
              let previous = SGStoredField.child(row, "previousState"),
              let state = Mirror(reflecting: previous).children.first?.value,
              let disabled = SGStoredField.child(state, "disabledType") else { return false }
        switch String(describing: disabled) {
        case "dimmed", "blocked", "inactive", "disabled": return true
        default: return false
        }
    }

    @objc(searchTrack:)
    static func searchTrack(_ content: UIView) -> String? {
        guard let model = props(content) else { return nil }
        let item: Any
        if String(reflecting: type(of: model)) == "Search_FeatureImpl.MainSERPListContentStructure" {
            guard let entry = Mirror(reflecting: model).children.first, entry.label == "track",
                  let track = SGStoredField.child(entry.value, "props") else { return nil }
            item = track
        } else {
            item = model
        }
        if let entity = SGStoredField.child(item, "entity"),
           let uri = SGStoredField.child(entity, "uri") as? URL {
            return uri.absoluteString
        }
        return (SGStoredField.child(item, "uri") as? URL)?.absoluteString
    }

    @objc(searchContent:)
    static func searchContent(_ row: UIView) -> UIView? {
        SGStoredField.child(row, "contentView") as? UIView
    }

    @objc(subtitleIn:)
    static func subtitle(in row: UIView) -> UIView? {
        SGStoredField.child(row, "subtitleView") as? UIView
    }

    @objc(popularRank:more:less:)
    static func popularRank(_ content: UIView, more: UnsafeMutablePointer<ObjCBool>,
                            less: UnsafeMutablePointer<ObjCBool>) -> Int {
        guard let model = props(content),
              String(reflecting: type(of: model)) == "CreatorPages_CreatorPageImpl.LCR_Structure",
              let item = Mirror(reflecting: model).children.first else { return 0 }
        let track: Any
        switch item.label {
        case "popularTrack":
            track = item.value
        case "popularTracksFooter":
            guard let preview = SGStoredField.child(item.value, "trackItem") else { return 0 }
            track = preview
            more.pointee = true
        case "footer":
            less.pointee = true
            return 0
        default:
            return 0
        }
        return SGStoredField.child(track, "indexNumber") as? Int ?? 0
    }
}
