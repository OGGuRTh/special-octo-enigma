import Foundation
import UIKit

enum PasscodeEditorMode: Equatable {
    case passcode
    case dialer
}

nonisolated enum DialerKey: String, CaseIterable, Identifiable {
    case one, two, three, four, five, six, seven, eight, nine, star, zero, pound

    var id: String { rawValue }

    var label: String {
        switch self {
        case .one: return "1"
        case .two: return "2"
        case .three: return "3"
        case .four: return "4"
        case .five: return "5"
        case .six: return "6"
        case .seven: return "7"
        case .eight: return "8"
        case .nine: return "9"
        case .star: return "*"
        case .zero: return "0"
        case .pound: return "#"
        }
    }

    var marker: String {
        switch self {
        case .one: return "-1-"
        case .two: return "-2-A B C"
        case .three: return "-3-D E F"
        case .four: return "-4-G H I"
        case .five: return "-5-J K L"
        case .six: return "-6-M N O"
        case .seven: return "-7-P Q R S"
        case .eight: return "-8-T U V"
        case .nine: return "-9-W X Y Z"
        case .star: return "-*-"
        case .zero: return "-0-+"
        case .pound: return "-#-"
        }
    }

    private static let appearanceSuffixes = [
        "--mask.png", "--white.png", "-hi-mask.png",
        "-hi-white.png", "--white-bold.png", "--mask-bold.png"
    ]

    func matches(fileName: String) -> Bool {
        let lower = fileName.lowercased()
        guard lower.hasSuffix(".png") else { return false }


        if self == .zero { return lower.contains("-0-") }
        return lower.contains(marker.lowercased())
    }

    func generatedFileNames(regionCode: String) -> [String] {
        let prefix = regionCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let safePrefix = prefix.isEmpty ? "other" : prefix
        return Self.appearanceSuffixes.map { safePrefix + marker + $0 }
    }

    static func key(forFileName fileName: String) -> DialerKey? {
        allCases.first { $0.matches(fileName: fileName) }
    }

    static func matchesAnyKey(fileName: String) -> Bool {
        key(forFileName: fileName) != nil
    }
}

nonisolated struct DialerTarget {
    let key: DialerKey
    let relativePath: String
    let pixelSize: CGSize
}

nonisolated enum DialerOperationError: LocalizedError {
    case containerNotFound
    case cacheNotFound
    case missingKeys([String])
    case invalidImage
    case missingRenderedKeys([String])
    case pairingMissing
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .containerNotFound:
            return L("Не найден контейнер приложения «Телефон». Откройте звонилку и повторите попытку.")
        case .cacheNotFound:
            return L("Кэш клавиш звонилки не найден. Откройте номеронабиратель, чтобы iOS создала файлы TelephonyUI.")
        case .missingKeys(let keys):
            return L("В кэше найдены не все клавиши: %@. Откройте номеронабиратель и смените светлое/тёмное оформление, затем повторите.", keys.joined(separator: ", "))
        case .invalidImage:
            return L("Не удалось обработать выбранное изображение.")
        case .missingRenderedKeys(let keys):
            return L("Нет изображений клавиш: %@.", keys.joined(separator: ", "))
        case .pairingMissing:
            return L("Файл сопряжения не найден.")
        case .writeFailed(let message):
            return L("Не удалось записать клавиши звонилки: %@", message)
        }
    }
}

nonisolated enum DialerImageRenderer {
    static func resizeRenderedKey(from data: Data, pixelSize: CGSize) -> Data? {
        guard let source = UIImage(data: data), source.size.width > 0, source.size.height > 0 else { return nil }
        let width = max(1, min(2500, Int(pixelSize.width.rounded())))
        let height = max(1, min(2500, Int(pixelSize.height.rounded())))
        let targetSize = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { context in
            context.cgContext.clear(CGRect(origin: .zero, size: targetSize))
            context.cgContext.interpolationQuality = .high
            source.draw(in: CGRect(origin: .zero, size: targetSize))
        }.pngData()
    }
}
