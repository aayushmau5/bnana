import SwiftUI

@objc(BnanaLogDate)
public final class BnanaLogDate: NSObject {
    @objc public static func registerView() {
        MobNativeViewRegistry.shared.register("Bnana_LogDate") { props, send in
            guard let id = props["counter_id"] as? Int else { return AnyView(EmptyView()) }
            return AnyView(LogDateRow { day in
                send("log", ["counter_id": id, "date": day])
            }.id(id))
        }
    }
}

private struct LogDateRow: View {
    let log: (String) -> Void
    @State private var date = Date.now

    var body: some View {
        HStack {
            DatePicker("Log date", selection: $date, in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.compact)
                .labelsHidden()
            Spacer()
            Button("Log date") {
                // Last Time records the local calendar day, even near midnight.
                let format = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
                log(date.formatted(format))
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}
