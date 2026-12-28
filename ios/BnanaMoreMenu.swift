import SwiftUI

@objc(BnanaMoreMenu)
public final class BnanaMoreMenu: NSObject {
    @objc public static func registerView() {
        MobNativeViewRegistry.shared.register("Bnana_MoreMenu") { props, send in
            let items = props["menu_items"] as? [[String: Any]] ?? []
            let label = props["menu_label"] as? String ?? "More"

            // The label itself is the presentation anchor, including in split view.
            return AnyView(Menu {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    if let title = item["title"] as? String,
                       let icon = item["icon"] as? String,
                       let action = item["action"] as? String {
                        Button(role: item["destructive"] as? Bool == true ? .destructive : nil) {
                            send("select", ["action": action])
                        } label: {
                            Label(title, systemImage: icon)
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 21))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
                    .accessibilityLabel(label)
            })
        }
    }
}
