import AirliftFFI
import Compression
import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension View {
    @ViewBuilder
    func applyiOS16ListHeaderProminence() -> some View {
        if #available(iOS 16.0, *) {
            self.headerProminence(.increased)
        } else {
            self
        }
    }

    @ViewBuilder
    func applyiOS17SheetModifiers() -> some View {
        if #available(iOS 17.0, *) {
            self
                .presentationDetents([.medium, .fraction(0.70)])
                .presentationDragIndicator(.hidden)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatibleOnChange<V: Equatable>(of value: V, initial: Bool = false, action: @escaping (_ oldValue: V, _ newValue: V) -> Void) -> some View {
        if #available(iOS 17.0, *) {
            self.onChange(of: value, initial: initial) { old, new in
                action(old, new)
            }
        } else {
            self.onChange(of: value) { newValue in
                action(newValue, newValue)
            }
            .onAppear {
                if initial {
                    action(value, value)
                }
            }
        }
    }
}
