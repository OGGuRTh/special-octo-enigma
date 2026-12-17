






import Foundation

func getbmhash() -> String? {
    let path = "/private/preboot"
    let fm = FileManager.default
    guard let regex = try? NSRegularExpression(pattern: "^[A-Fa-f0-9]{64,128}$") else {
        globallogger.log("(getbmhash) Не удалось подготовить проверку хеша.")
        return nil
    }

    guard let enumerator = fm.enumerator(atPath: path) else {
        globallogger.log("(getbmhash) Не удалось прочитать содержимое пути: \(path)")
        return nil
    }

    for case let file as String in enumerator {
        let name = (file as NSString).lastPathComponent
        let range = NSRange(name.startIndex..<name.endIndex, in: name)

        if regex.firstMatch(in: name, range: range) != nil {
            globallogger.log("(getbmhash) Найден подходящий хеш: \(name)")
            return name
        }
    }

    globallogger.log("(getbmhash) Подходящий хеш не найден.")
    return nil
}
