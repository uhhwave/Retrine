import SwiftUI

@objc(HarnessInformation)
final class HarnessInformation: NSObject {
    private struct Item: Hashable {
        let id: String
        let title: String
        let subtitle: String
    }

    @objc(itemWithID:title:subtitle:)
    static func item(id: String, title: String, subtitle: String) -> Any {
        Item(id: id, title: title, subtitle: subtitle)
    }
}

private struct ElementView: View {
    struct Props {
        struct Title { let text: String }
        let text: Title
    }
    let props: Props
    var body: some View {
        HStack {
            Text(props.text.text)
            Button("Change") {}
        }
    }
}

@objc(SGHarnessTooltip)
final class SGHarnessTooltip: NSObject {
    @MainActor @objc(hostWithTitle:)
    static func host(title: String) -> UIViewController {
        let element = ElementView(props: .init(text: .init(text: title)))
        return UIHostingController(rootView: AnyView(AnyView(element).environment(\.colorScheme, .light)))
    }
}
