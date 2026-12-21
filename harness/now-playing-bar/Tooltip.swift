import SwiftUI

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
