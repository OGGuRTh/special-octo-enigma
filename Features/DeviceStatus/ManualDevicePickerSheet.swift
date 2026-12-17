import AirliftFFI
import Darwin
import SwiftUI

struct ManualDevicePickerSheet: View {
    @Binding var savedDeviceIndex: Int
    @Binding var debugDeviceIdentifier: String
    @Binding var isManualDeviceOverride: Bool
    let currentDetectedIndex: Int?
    let catalog: [(name: String, asset: String)]
    var onResetToAuto: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            ScrollViewReader { proxy in
                List {
                    Section {
                        Button {
                            isManualDeviceOverride = false
                            debugDeviceIdentifier = ""
                            onResetToAuto()
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "wand.and.stars")
                                    .foregroundColor(.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("Определять автоматически"))
                                        .fontWeight(.semibold)
                                        .foregroundColor(.primary)
                                    Text(L("Точное определение модели и цвета через систему и эксплойт"))
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if !isManualDeviceOverride {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.green)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    Section(header: Text(L("Каталог устройств и расцветок"))) {
                        ForEach(Array(catalog.enumerated()), id: \.offset) { index, item in
                            let activeIndex = isManualDeviceOverride ? savedDeviceIndex : currentDetectedIndex
                            let isSelected = (activeIndex == index)

                            Button {
                                isManualDeviceOverride = true
                                savedDeviceIndex = index
                                debugDeviceIdentifier = item.asset
                                dismiss()
                            } label: {
                                HStack {
                                    let formattedName = item.name
                                        .replacingOccurrences(of: " Pro", with: "\u{00A0}Pro")
                                        .replacingOccurrences(of: " Max", with: "\u{00A0}Max")
                                    Text(formattedName)
                                        .fontWeight(isSelected ? .semibold : .regular)
                                        .foregroundColor(isSelected ? .blue : .primary)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(.blue)
                                            .font(.system(size: 14, weight: .bold))
                                    }
                                }
                            }
                            .id("item-\(index)")
                        }
                    }
                }
                .onAppear {
                    DispatchQueue.main.async {
                        let targetIndex = isManualDeviceOverride && savedDeviceIndex >= 0 ? savedDeviceIndex : currentDetectedIndex
                        if let targetIndex {
                            proxy.scrollTo("item-\(targetIndex)", anchor: .center)
                        }
                    }
                }
            }
            .navigationTitle(L("Сменить цвет и модель"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }
}


