struct CreativeWork { let uri: URL }
struct Template { let creativeWork: CreativeWork }
final class Page: NSObject { let template: Template; init(_ uri: String) { template = Template(creativeWork: CreativeWork(uri: URL(string: uri)!)) } }
final class WrongShape: NSObject { let creativeWork = CreativeWork(uri: URL(string: "spotify:album:4eLPsYPBmXABThSJ821sqY")!) }
let album = "spotify:album:4eLPsYPBmXABThSJ821sqY"
guard SGAlbumQueuePage.albumURI(Page(album)) == album,
      SGAlbumQueuePage.albumURI(Page("spotify:episode:4eLPsYPBmXABThSJ821sqY")) == nil,
      SGAlbumQueuePage.albumURI(WrongShape()) == nil,
      SGAlbumQueuePage.albumURI(NSObject()) == nil else {
    print("FAIL: album page identity")
    exit(1)
}
print("4 album page identity checks passed")

final class BorrowedTemplate: NSObject {
    let creativeWork = CreativeWork(uri: URL(string: album)!)
}
final class BorrowingPage: NSObject {
    unowned let template: BorrowedTemplate
    init(_ template: BorrowedTemplate) { self.template = template }
}
// Keep the referent alive so the unsafe implementation fails the check without trapping.
let liveTemplate = BorrowedTemplate()
guard SGAlbumQueuePage.albumURI(BorrowingPage(liveTemplate)) == nil else {
    print("FAIL: a borrowed album template was followed")
    exit(1)
}
print("borrowed template rejected")
