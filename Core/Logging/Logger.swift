


import Foundation
import Darwin
import Combine
import SwiftUI

let globallogger = Logger()



enum LogLevel: Int, CaseIterable {
    case debug, info, success, warning, error

    var iconName: String {
        switch self {
        case .debug: return "ellipsis.circle"
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    var tint: Color {
        switch self {
        case .debug: return .secondary
        case .info: return .blue
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }

    var label: String {
        switch self {
        case .debug: return "Отладка"
        case .info: return "Инфо"
        case .success: return "Успех"
        case .warning: return "Предупреждение"
        case .error: return "Ошибка"
        }
    }
}

enum LogCategory: String, CaseIterable, Identifiable {
    case app
    case network
    case themes
    case system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .app: return "Приложение"
        case .network: return "Сеть"
        case .themes: return "Темы"
        case .system: return "Система"
        }
    }

    var iconName: String {
        switch self {
        case .app: return "app.badge"
        case .network: return "wifi"
        case .themes: return "paintbrush.fill"
        case .system: return "gearshape.fill"
        }
    }





    fileprivate static func detect(from message: String) -> LogCategory {
        let l = message.lowercased()
        if l.contains("airlift") || l.contains("sparserestore") || l.contains("sparse restore") || l.contains("mobilebackup") || l.contains("wi-fi") || l.contains("vpn") || l.contains("pairing") || l.contains("сопряж") {
            return .network
        }
        if l.contains("mdc") || l.contains("escape") || l.contains("jailbreak/root") || l.contains("fontpatcher")
            || l.contains("footnotejailbreak") || l.contains("шрифт") || l.contains("тема") || l.contains("обо") || l.contains("poster") {
            return .themes
        }
        if l.contains("(ds)") || l.contains("(ka)") || l.contains("(icon)") || l.contains("(zip)")
            || l.contains("fetchkcache") || l.contains("getbmhash") || l.contains("livecontainer")
            || l.contains("kernel") || l.contains("exploit") || l.contains("panic") {
            return .system
        }
        return .app
    }

    fileprivate static func detectLevel(from message: String) -> LogLevel {
        let l = message.lowercased()
        if l.contains("error") || l.contains("fail") || l.contains("denied") || l.contains("exception") || l.contains("ошибк") {
            return .error
        }
        if l.contains("warn") || l.contains("attention") {
            return .warning
        }
        if l.contains("success") || l.contains("ready") || l.contains(" ok") || l.hasSuffix("ok") || l.contains("complete") || l.contains("успеш") {
            return .success
        }
        return .info
    }
}

struct LogEntry: Identifiable {
    let id: Int
    let timestamp: Date
    var message: String
    var level: LogLevel
    var category: LogCategory
    var repeatCount: Int = 1
}

class Logger: ObservableObject {
    @Published var logs: [String] = []
    @Published var entries: [LogEntry] = []
    private var nextEntryID = 0






    private let maxRetainedEntries = 4000
    private let trimSlack = 500

    private var lastmessage: String?
    private var repeatCount = 0
    private var lastwasdivider = false
    private var pendingdivider = false
    private var stdoutpipe: Pipe?
    private var panding = ""
    private var ogstdout: Int32 = -1
    private var ogstderr: Int32 = -1
    private var logfileurl: URL?
    private var logfilehandle: FileHandle?





    private var writesSinceSync = 0
    private let syncEveryNWrites = 40
    private let nobullshitkey = "loggernobullshit"
    private let ignoredlogsubstrings = [
        "Faulty glyph",
        "outline detected - replacing with a space/null glyph",
        "Gesture:",
        "tcp_output [",
        "Error Domain=",
        "com.apple.UIKit.dragInitiation",
        "OSLOG",
        "_UISystemGestureGateGestureRecognizer",
        "NSError",
        "UITouch",
        "com.apple",
        "gestureRecognizers",
        "graph: {(",
        "UILongPressGestureRecognizer",
        "UIScrollViewPanGestureRecognizer",
        "UIScrollViewDelayedTouchesBeganGestureRecognizer",
        "_UISwipeActionPanGestureRecognizer",
        "_UISecondaryClickDriverGestureRecognizer",
        "SwiftUI.UIHostingViewDebugLayer",
        "ValueType:",
        "EventType:",
        "AttributeDataLength:",
        "AttributeData:",
        "SenderID:",
        "Timestamp:",
        "TransducerType:",
        "TransducerIndex:",
        "GenerationCount:",
        "WillUpdateMask:",
        "DidUpdateMask:",
        "Pressure:",
        "AuxiliaryPressure:",
        "TiltX:",
        "TiltY:",
        "MajorRadius:",
        "MinorRadius:",
        "Accuracy:",
        "Quality:",
        "Density:",
        "Irregularity:",
        "Range:",
        "Touch:",
        "Events:",
        "ChildEvents:",
        "DisplayIntegrated:",
        "BuiltIn:",
        "EventMask:",
        "ButtonMask:",
        "Flags:",
        "Identity:",
        "Twist:",
        "X:",
        "Y:",
        "Z:",
        "Total Latency:",
        "Timestamp type:",
        "lara[",
        "};",
        "NSLayoutConstraint",
        "   \"",
    ]

    init() {
        setuplogfile()
    }





    func log(_ message: String) {
        log(message, level: nil, category: nil)
    }



    func log(_ message: String, level: LogLevel?, category: LogCategory?) {
        let resolvedLevel = level ?? LogCategory.detectLevel(from: message)
        let resolvedCategory = category ?? LogCategory.detect(from: message)

        DispatchQueue.main.async {
            let dividersEnabled = !UserDefaults.standard.bool(forKey: self.nobullshitkey)
            if dividersEnabled && self.pendingdivider {
                self.divider()
                self.pendingdivider = false
            } else if !dividersEnabled {
                self.pendingdivider = false
                self.lastwasdivider = false
            }

            if message == self.lastmessage {
                self.repeatCount += 1
                if let lastIndex = self.logs.indices.last {
                    self.logs[lastIndex] = "\(message) (\(self.repeatCount + 1)x)"
                }
                if let lastIndex = self.entries.indices.last {
                    self.entries[lastIndex].repeatCount += 1
                }
            } else {
                self.repeatCount = 0
                if dividersEnabled {
                    if self.lastwasdivider || self.logs.isEmpty {
                        self.logs.append(message)
                    } else {
                        if let lastIdx = self.logs.indices.last {
                            self.logs[lastIdx] += "\n" + message
                        }
                    }
                } else {
                    self.logs.append(message)
                }
                self.entries.append(LogEntry(id: self.nextEntryID, timestamp: Date(), message: message, level: resolvedLevel, category: resolvedCategory))
                self.nextEntryID += 1
                self.lastmessage = message
            }

            self.lastwasdivider = false
            self.trimIfNeeded()
        }

        appendtofile([message])
        emit(message)
    }

    func divider() {
        if UserDefaults.standard.bool(forKey: nobullshitkey) { return }
        DispatchQueue.main.async {
            self.lastwasdivider = true
            self.lastmessage = nil
            self.repeatCount = 0
        }
    }
    
    func enclosedlog(_ message: String) {
        if UserDefaults.standard.bool(forKey: nobullshitkey) {
            log(message)
            return
        }
        DispatchQueue.main.async {
            if !self.lastwasdivider && !self.logs.isEmpty {
                self.divider()
            }

            if self.lastwasdivider || self.logs.isEmpty {
                self.logs.append(message)
            } else {
                if let lastIdx = self.logs.indices.last {
                    self.logs[lastIdx] += "\n" + message
                }
            }

            self.lastwasdivider = false
            self.pendingdivider = true
        }
    }
    
    func flushdivider() {
        if UserDefaults.standard.bool(forKey: nobullshitkey) { return }
        DispatchQueue.main.async {
            if self.pendingdivider {
                self.divider()
                self.pendingdivider = false
            }
        }
    }

    func clear() {
        DispatchQueue.main.async {
            self.logs.removeAll()
            self.entries.removeAll()
            self.lastwasdivider = false
            self.pendingdivider = false
            self.lastmessage = nil
            self.repeatCount = 0
        }
        if let url = logfileurl {
            try? logfilehandle?.close()
            try? "".write(to: url, atomically: true, encoding: .utf8)
            logfilehandle = try? FileHandle(forWritingTo: url)
        }
    }

    func capture() {
        if stdoutpipe != nil { return }
        reopenlogfileondemand()

        let pipe = Pipe()
        stdoutpipe = pipe

        ogstdout = dup(STDOUT_FILENO)
        ogstderr = dup(STDERR_FILENO)

        setvbuf(stdout, nil, _IOLBF, 0)
        setvbuf(stderr, nil, _IOLBF, 0)

        dup2(pipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        dup2(pipe.fileHandleForWriting.fileDescriptor, STDERR_FILENO)

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { return }
            guard let chunk = String(data: data, encoding: .utf8), !chunk.isEmpty else { return }
            self?.appendraw(chunk)
        }
    }

    func stopcapture() {
        guard let pipe = stdoutpipe else { return }
        pipe.fileHandleForReading.readabilityHandler = nil

        if ogstdout != -1 {
            dup2(ogstdout, STDOUT_FILENO)
            close(ogstdout)
            ogstdout = -1
        }
        if ogstderr != -1 {
            dup2(ogstderr, STDERR_FILENO)
            close(ogstderr)
            ogstderr = -1
        }

        try? pipe.fileHandleForWriting.close()
        try? pipe.fileHandleForReading.close()
        stdoutpipe = nil

        if let handle = logfilehandle {
            try? handle.synchronize()
            try? handle.close()
            logfilehandle = nil
        }
    }

    private func appendraw(_ chunk: String) {
        let text = panding + chunk
        let lines = text.components(separatedBy: "\n")
        panding = lines.last ?? ""
        let actualLines = lines.dropLast()
        if !actualLines.isEmpty {
            let filtered = actualLines.filter { !shouldignore($0) }
            DispatchQueue.main.async {
                self.logs.append(contentsOf: filtered)
                for line in filtered {
                    self.entries.append(LogEntry(id: self.nextEntryID, timestamp: Date(), message: line, level: LogCategory.detectLevel(from: line), category: LogCategory.detect(from: line)))
                    self.nextEntryID += 1
                }
                self.trimIfNeeded()
            }
            appendtofile(filtered)
            for line in filtered {
                emit(line)
            }
        }
    }

    private func emit(_ message: String) {
        if shouldignore(message) { return }
        guard ogstdout != -1 else { return }
        let line = message + "\n"
        line.withCString { ptr in
            _ = Darwin.write(ogstdout, ptr, strlen(ptr))
        }
    }

    private func shouldignore(_ message: String) -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return true
        }
        if isgarbageline(trimmed) {
            return true
        }
        for fragment in ignoredlogsubstrings {
            if message.contains(fragment) {
                return true
            }
        }
        return false
    }

    private func isgarbageline(_ line: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "0123456789-+|*.:(){}[]/\\_ \t")
        if line.unicodeScalars.allSatisfy({ allowed.contains($0) }) {
            return true
        }
        if line == ")}" || line == ")}," || line == ")}))" {
            return true
        }
        return false
    }

    private func setuplogfile() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("swissknife.log")
        logfileurl = url

        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }

        FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [
            FileAttributeKey.protectionKey: FileProtectionType.none
        ])

        logfilehandle = try? FileHandle(forWritingTo: url)
        _ = try? logfilehandle?.seekToEnd()

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let separator = "Swiss Knife запущен: \(formatter.string(from: Date()))"
        self.logs = [separator]
        self.entries = [LogEntry(id: nextEntryID, timestamp: Date(), message: separator, level: .info, category: .app)]
        nextEntryID += 1
        self.lastwasdivider = true

        if let data = (separator + "\n").data(using: .utf8) {
            try? logfilehandle?.write(contentsOf: data)
            try? logfilehandle?.synchronize()
        }
    }

    private func reopenlogfileondemand() {
        if logfilehandle != nil { return }
        guard let url = logfileurl else { return }
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [
                FileAttributeKey.protectionKey: FileProtectionType.none
            ])
        }
        logfilehandle = try? FileHandle(forWritingTo: url)
        _ = try? logfilehandle?.seekToEnd()
    }











    private func appendtofile(_ lines: [String]) {
        guard let handle = logfilehandle else { return }
        let filtered = lines.filter { !shouldignore($0) }
        guard !filtered.isEmpty else { return }
        let text = filtered.joined(separator: "\n") + "\n"
        guard let data = text.data(using: .utf8) else { return }
        try? handle.write(contentsOf: data)

        writesSinceSync += 1
        if writesSinceSync >= syncEveryNWrites {
            writesSinceSync = 0
            try? handle.synchronize()
        }
    }






    private func trimIfNeeded() {
        let overflow = entries.count - (maxRetainedEntries + trimSlack)
        guard overflow > 0 else { return }
        let dropCount = overflow + trimSlack
        entries.removeFirst(min(dropCount, entries.count))
        if logs.count > maxRetainedEntries + trimSlack {
            logs.removeFirst(min(dropCount, logs.count))
        }
    }
}

extension Logger {
    nonisolated static func russianDescription(of error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch URLError.Code(rawValue: nsError.code) {
            case .badURL: return "Некорректный адрес ресурса."
            case .timedOut: return "Превышено время ожидания ответа."
            case .cannotFindHost: return "Сервер не найден. Проверьте адрес и DNS."
            case .cannotConnectToHost: return "Не удалось подключиться к серверу."
            case .networkConnectionLost: return "Сетевое соединение прервано."
            case .notConnectedToInternet: return "Нет подключения к интернету."
            case .badServerResponse: return "Сервер вернул некорректный ответ."
            case .secureConnectionFailed: return "Не удалось установить защищённое соединение."
            case .serverCertificateUntrusted: return "Сертификат сервера не прошёл проверку."
            default: break
            }
        }
        if nsError.domain == NSCocoaErrorDomain {
            switch nsError.code {
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError:
                return "Файл или каталог не найден."
            case NSFileReadNoPermissionError:
                return "Нет разрешения на чтение файла."
            case NSFileWriteNoPermissionError:
                return "Нет разрешения на запись файла."
            case NSFileWriteOutOfSpaceError:
                return "Недостаточно свободного места для записи."
            case NSFileReadCorruptFileError:
                return "Файл повреждён или имеет неподдерживаемый формат."
            case NSPropertyListReadCorruptError:
                return "Property List повреждён или имеет неподдерживаемый формат."
            default: break
            }
        }
        return "\(nsError.localizedDescription) (домен: \(nsError.domain), код: \(nsError.code))"
    }
}
