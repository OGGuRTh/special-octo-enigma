






import Foundation

func islcinstalled() -> Bool {
    if Bundle.main.path(forResource: "LCAppInfo", ofType: "plist") != nil {
        globallogger.log("\nLiveContainer обнаружен по файлу LCAppInfo.plist.")
        return true
    }

    globallogger.log("\nLiveContainer не обнаружен.")
    return false
}
