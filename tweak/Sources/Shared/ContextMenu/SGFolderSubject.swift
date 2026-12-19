import Foundation

@objc(SGFolderSubject)
final class SGFolderSubject: NSObject {
    @objc let uri: String
    @objc let title: String?

    private init?(_ value: String?, title: String?) {
        guard let value, SGValidFolderURI(value) else { return nil }
        uri = value
        self.title = title
    }

    private static func stored(_ object: Any, _ field: String) -> Any? {
        guard let value = SGStoredField.child(object, field) else { return nil }
        let mirror = Mirror(reflecting: value)
        return mirror.displayStyle == .optional ? mirror.children.first?.value : value
    }

    @objc(header:pageURI:)
    static func header(_ controller: NSObject, pageURI: String?) -> SGFolderSubject? {
        let model = stored(controller, "viewBinder").flatMap { stored($0, "model") }
        let url = model.flatMap { SGStoredField.child($0, "URL") as? URL }
        if let pageURI, let url, url.absoluteString != pageURI { return nil }
        return SGFolderSubject(pageURI ?? url?.absoluteString,
                               title: model.flatMap { SGStoredField.child($0, "title") as? String })
    }

    @objc(sheet:)
    static func sheet(_ sheet: NSObject) -> SGFolderSubject? {
        var result: SGFolderSubject?
        for data in SGSongMenuModel.actions(sheet) {
            var action = data
            if NSStringFromClass(type(of: data)) == "SPTContextMenuTaskAction" {
                guard let resolved = SGSongMenuModel.object(data, "resolvedAction") else { continue }
                action = resolved
            }
            let candidate: SGFolderSubject?
            if String(describing: type(of: action)) == "YourLibraryMoveToFolderSubmenuAction" {
                let url = SGStoredField.child(action, "itemUri") as? URL
                candidate = SGFolderSubject(url?.absoluteString, title: nil)
            } else if let entity = stored(action, "entity"),
                      let info = SGStoredField.child(entity, "entityInfo") {
                guard let kind = SGStoredField.child(entity, "entityType"),
                      Mirror(reflecting: kind).children.first?.label == "folder" else { return nil }
                let url = SGStoredField.child(info, "uri") as? URL
                candidate = SGFolderSubject(url?.absoluteString, title: SGStoredField.child(info, "name") as? String)
            } else { continue }
            guard let candidate, result == nil || candidate.uri == result?.uri else { return nil }
            if result == nil || candidate.title?.isEmpty == false { result = candidate }
        }
        return result
    }
}
