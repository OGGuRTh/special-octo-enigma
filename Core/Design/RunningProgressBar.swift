import Combine
import SwiftUI



private struct ProgressBarPalette {
    var accent: Color { .accentColor }
    var successColor: Color { Color(.systemGreen) }
    var errorColor: Color { Color(.systemRed) }
    var track: Color { Color(.tertiarySystemFill) }
    var quietFill: Color { Color(.quaternarySystemFill) }
}

private enum BarPhase: Equatable {
    case idle
    case running
    case success
    case failure
}





struct RunningProgressBar: View {
    var isSuccess: Bool = false
    var isError: Bool = false
    var errorMessage: String? = nil
    var customStatus: String? = nil

    var fraction: Double? = nil

    var isActive: Bool = true

    var onDismiss: (() -> Void)? = nil

    @ObservedObject private var logger = globallogger

    @State private var displayed: Double = 0.08
    @State private var logTarget: Double = 0.08
    @State private var logBaseline: Int = 0
    @State private var entryBaseline: Int = -1
    @State private var autoError: String? = nil
    @State private var liveStatus: String? = nil
    @State private var logSuccess: Bool = false
    @State private var suppressAnimation: Bool = false
    @State private var errorExpanded: Bool = false
    @State private var shimmerPhase: CGFloat = -0.6
    @State private var lastPhase: BarPhase = .idle

    private let ticker = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()
    private let stripHeight: CGFloat = 8

    private var theme: ProgressBarPalette { ProgressBarPalette() }



    private var phase: BarPhase {
        if isError || autoError != nil { return .failure }
        if isSuccess || (logSuccess && fraction == nil) { return .success }
        return isActive ? .running : .idle
    }

    private var tint: Color {
        switch phase {
        case .failure: return theme.errorColor
        case .success: return theme.successColor
        case .running, .idle: return theme.accent
        }
    }

    private var glyphName: String {
        switch phase {
        case .failure: return "exclamationmark.triangle.fill"
        case .success: return "checkmark"
        case .running, .idle: return "info.circle.fill"
        }
    }

    private var barValue: Double {
        min(1.0, max(0.04, fraction ?? displayed))
    }

    private var stripValue: Double {
        phase == .running ? barValue : 1.0
    }

    private var cardFill: Color {
        switch phase {
        case .failure: return theme.errorColor.opacity(0.12)
        case .success: return theme.successColor.opacity(0.12)
        case .running, .idle: return theme.quietFill
        }
    }

    private var messageLineLimit: Int? {
        if phase == .failure { return errorExpanded ? nil : 3 }
        return 2
    }

    private var messageText: String {
        switch phase {
        case .failure:
            if isError, let message = errorMessage, !message.isEmpty { return L(message) }
            if let auto = autoError, !auto.isEmpty { return auto }
            return L("Ошибка выполнения")
        case .success:
            if let custom = customStatus, !custom.isEmpty { return L(custom) }
            return L("Успешно применено")
        case .idle:
            return customStatus.map { L($0) } ?? ""
        case .running:
            if let custom = customStatus, !custom.isEmpty { return L(custom) }
            if let live = liveStatus, !live.isEmpty { return live }
            if barValue < 0.3 { return L("Подключение к устройству...") }
            if barValue < 0.7 { return L("Передача данных...") }
            return L("Применение изменений...")
        }
    }



    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                statusTile

                Text(messageText)
                    .font(.subheadline.weight(phase == .failure ? .regular : .medium))
                    .foregroundColor(phase == .failure ? theme.errorColor : .primary)
                    .lineLimit(messageLineLimit)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(FluidSpring.snappy, value: messageText)

                trailingAccessory
            }

            if phase != .idle {
                progressStrip
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .fill(cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .stroke(theme.errorColor.opacity(phase == .failure ? 0.35 : 0), lineWidth: 1)
        )
        .animation(FluidSpring.snappy, value: phase)
        .contentShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .onTapGesture {
            guard phase == .failure else { return }
            withAnimation(FluidSpring.snappy) { errorExpanded.toggle() }
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = messageText
            } label: {
                Label(L("Скопировать"), systemImage: "doc.on.doc")
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            lastPhase = phase
            beginSession()
            withAnimation(Animation.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                shimmerPhase = 1.0
            }
        }
        .onReceive(ticker) { _ in
            guard phase == .running else { return }
            evaluateLogs()
            advanceProgress()
        }
        .compatibleOnChange(of: logger.logs.count) { _, _ in
            if phase == .running { evaluateLogs() }
        }
        .compatibleOnChange(of: phase) { _, newPhase in
            defer { lastPhase = newPhase }
            guard lastPhase == .running else { return }
            if newPhase == .success {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else if newPhase == .failure {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
        .compatibleOnChange(of: isActive) { _, newValue in
            if newValue { beginSession() }
        }
        .compatibleOnChange(of: isError) { _, newValue in
            if !newValue { beginSession() }
        }
        .compatibleOnChange(of: isSuccess) { _, newValue in
            if !newValue { beginSession() }
        }
    }



    private var statusTile: some View {
        IconTile(tint: tint) {
            if phase == .running {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .scaleEffect(0.7)
            } else {
                Image(systemName: glyphName)
                    .font(.system(size: Metrics.tileSize * 0.5, weight: .bold))
                    .foregroundColor(.white)
            }
        }
        .animation(FluidSpring.snappy, value: phase)
    }

    @ViewBuilder
    private var trailingAccessory: some View {
        if phase == .running {
            Text("\(Int(barValue * 100))%")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundColor(.secondary)
        } else if let onDismiss = onDismiss {
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(Color(.tertiaryLabel))
            }
            .buttonStyle(BorderlessButtonStyle())
        }
    }

    private var progressStrip: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(theme.track)

                Capsule()
                    .fill(tileGradient(tint))
                    .frame(width: max(stripHeight, proxy.size.width * CGFloat(stripValue)))
                    .overlay(shimmer)
                    .shadow(color: tint.opacity(0.35), radius: 4, x: 0, y: 2)
                    .animation(suppressAnimation ? nil : FluidSpring.smooth, value: stripValue)
                    .animation(suppressAnimation ? nil : FluidSpring.snappy, value: phase)
            }
        }
        .frame(height: stripHeight)
    }

    private var shimmer: some View {
        GeometryReader { proxy in
            LinearGradient(
                colors: [.clear, Color.white.opacity(0.38), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: proxy.size.width * 0.5)
            .offset(x: proxy.size.width * shimmerPhase)
        }
        .clipShape(Capsule())
        .opacity(phase == .running ? 1 : 0)
        .allowsHitTesting(false)
    }



    private static let successMarkers = [
        "successfully wrote",
        "restored original books.plist",
        "successfully batch-wrote"
    ]

    private func beginSession() {
        suppressAnimation = true
        logBaseline = logger.logs.count
        entryBaseline = logger.entries.last?.id ?? -1
        autoError = nil
        liveStatus = nil
        logSuccess = false
        errorExpanded = false
        logTarget = 0.08
        displayed = 0.08
        DispatchQueue.main.async {
            suppressAnimation = false
        }
    }


    private func evaluateLogs() {
        let allLogs = logger.logs
        if allLogs.count < logBaseline {
            beginSession()
            return
        }

        let lines = allLogs.dropFirst(logBaseline)
            .flatMap { $0.components(separatedBy: .newlines) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let text = lines.joined(separator: " ").lowercased()

        let sessionEntries = logger.entries.filter { $0.id > entryBaseline }
        if let failed = sessionEntries.last(where: { $0.level == .error && $0.category != .system }) {
            autoError = failed.message
            return
        }
        if let latest = sessionEntries.last(where: { $0.category != .system && $0.level != .error }) {
            liveStatus = latest.message
        }

        if !lines.isEmpty, Self.successMarkers.contains(where: { text.contains($0) }) {
            logSuccess = true
            return
        }

        logTarget = Self.progressTarget(lines: lines, text: text, current: logTarget)
    }

    private func advanceProgress() {
        guard fraction == nil else { return }
        if logTarget > displayed {
            displayed += (logTarget - displayed) * 0.5
        } else if displayed < 0.94 {
            displayed += (0.94 - displayed) * 0.025
        }
    }

    private static func progressTarget(lines: [String], text: String, current: Double) -> Double {
        for line in lines.reversed() {
            let lower = line.lowercased()
            guard let range = lower.range(of: #"\[batch\s+(\d+)/(\d+)\]"#, options: .regularExpression) else { continue }
            let numbers = lower[range].split(whereSeparator: { !$0.isNumber }).compactMap { Double($0) }
            if numbers.count >= 2, numbers[1] > 0 {
                return max(current, 0.35 + (numbers[0] / numbers[1]) * 0.60)
            }
        }
        if text.contains("filecomplete sent") || text.contains("readyforsync") { return max(current, 0.90) }
        if text.contains("preparing to write") || text.contains("atc sync state") { return max(current, 0.55) }
        if text.contains("tunnel connected") || text.contains("afc client connected") { return max(current, 0.30) }
        if text.contains("rsd published") || text.contains("grappa") { return max(current, 0.15) }
        return current
    }
}
