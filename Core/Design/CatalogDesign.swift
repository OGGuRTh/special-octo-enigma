import SwiftUI
import UIKit




struct CatalogPalette {
    let isDark: Bool

    var accent: Color { .blue }
    var card: Color { Color(.systemBackground) }
    var field: Color { Color(.secondarySystemGroupedBackground) }
}

struct CatalogBackground: View {
    var body: some View {
        Color(.systemGroupedBackground).ignoresSafeArea()
    }
}



struct CatalogHeader: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
            Text(L(title))
                .font(.footnote.weight(.medium))
            Text("·")
                .foregroundStyle(.tertiary)
            Text(L(subtitle))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text("\(count)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

struct CatalogSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            CatalogPalette(isDark: false).field,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
    }
}

struct CatalogBadge: View {
    let text: String
    var systemImage: String? = nil
    var tint: Color = .blue

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(text)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(tint)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

struct CatalogPrimaryButton: View {
    let title: String
    var systemImage: String = "arrow.down.circle.fill"
    var isLoading = false
    var progress: Double? = nil
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView().controlSize(.small).tintCompat(.white)
                } else {
                    Image(systemName: systemImage)
                }
                Text(L(title))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.headline)
            .foregroundColor(isDisabled && !isLoading ? .secondary : .white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 12)
            .background(
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        if isLoading, let progress {
                            Color(.systemGray5)
                            Color.blue
                                .frame(width: geometry.size.width * CGFloat(min(max(progress, 0), 1)))
                        } else if isLoading {
                            Color.blue.opacity(0.75)
                        } else {
                            Color.blue.opacity(isDisabled ? 0.22 : 1)
                        }
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .animation(.linear(duration: 0.15), value: progress ?? 0)
        }
        .buttonStyle(PasscodeFluidPressButtonStyle())
        .disabled(isLoading || isDisabled)
        .accessibilityLabel(L(title))
    }
}

struct CatalogEmptyView: View {
    let systemImage: String
    let message: String
    var buttonTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text(L(message))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let buttonTitle, let action {
                Button(L(buttonTitle), action: action)
                    .font(.subheadline.weight(.semibold))
            }
        }
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
    }
}

struct CatalogRepositoryCard: View {
    let name: String
    let subtitle: String?
    let url: String
    let iconURL: URL?
    let count: Int?
    let isLoading: Bool
    let error: String?
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                CatalogRepositoryIcon(url: iconURL)

                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(L(subtitle))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                if isLoading {
                    ProgressView().controlSize(.small)
                }

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundColor(.red)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Удалить"))
            }

            HStack(spacing: 8) {
                Text(url)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let count {
                    Spacer(minLength: 4)
                    Text("\(count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if let error, !error.isEmpty {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 5)
    }
}

private struct CatalogRepositoryIcon: View {
    let url: URL?

    var body: some View {
        if let url {
            CompatAsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFill()
                } else {
                    fallback
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            fallback
        }
    }

    private var fallback: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
            .frame(width: 44, height: 44)
            .overlay {
                Image(systemName: "shippingbox")
                    .foregroundStyle(.secondary)
            }
    }
}

private struct CatalogCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content.background(
            Color(.systemBackground),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }
}

extension View {
    func catalogCard(cornerRadius: CGFloat = 14) -> some View {
        modifier(CatalogCardModifier(cornerRadius: cornerRadius))
    }
}
