import AirliftFFI
import Darwin
import SwiftUI

extension DeviceStatusHeaderView {
    func currentDisplayName() -> String {
        let rawName: String
        if isManualDeviceOverride, savedDeviceIndex >= 0, savedDeviceIndex < catalog.count {
            rawName = catalog[savedDeviceIndex].name
        } else if let idx = detectedCatalogIndex, idx >= 0, idx < catalog.count {
            rawName = catalog[idx].name
        } else if let detectedDeviceName, !detectedDeviceName.isEmpty {
            rawName = detectedDeviceName
        } else if let asset = resolvedDeviceAsset, let found = catalog.first(where: { $0.asset == asset }) {
            rawName = found.name
        } else {
            rawName = "iPhone"
        }

        return rawName
            .replacingOccurrences(of: " Pro", with: "\u{00A0}Pro")
            .replacingOccurrences(of: " Max", with: "\u{00A0}Max")
    }

    func mappedAssetKey(for asset: String) -> String? {
        if UIImage(named: asset) != nil {
            return asset
        }
        if asset == "iphone14ProMaxDeepPurple" {
            return "iphone14ProPurple"
        }
        if asset == "iphoneXsMaxSilver" || asset == "iphoneXsGold" || asset == "iphoneXsMaxGold" {
            return "iphoneXsilver"
        }
        if asset == "iphoneXsMaxSpaceGray" {
            return "iphoneXspaceGray"
        }
        if asset.hasPrefix("iphone12Mini") {
            return asset.replacingOccurrences(of: "12Mini", with: "12")
        }
        if asset.hasPrefix("iphone13Mini") {
            return asset.replacingOccurrences(of: "13Mini", with: "13")
        }
        if asset.hasPrefix("iphone14Plus") {
            return asset.replacingOccurrences(of: "14Plus", with: "14")
        }
        if asset.hasPrefix("iphone15Plus") {
            return asset.replacingOccurrences(of: "15Plus", with: "15")
        }
        if asset.hasPrefix("iphone16Plus") {
            return asset.replacingOccurrences(of: "16Plus", with: "16")
        }
        if asset.hasPrefix("iphone16e") {
            return asset.replacingOccurrences(of: "16e", with: "16")
        }
        if asset.hasPrefix("iphone17e") {
            return asset.replacingOccurrences(of: "17e", with: "17")
        }
        if asset.hasPrefix("iphone12ProMax") {
            return asset.replacingOccurrences(of: "ProMax", with: "pro")
        }
        if asset.hasPrefix("iphone11ProMax") || asset.hasPrefix("iphone13ProMax") || asset.hasPrefix("iphone14ProMax") || asset.hasPrefix("iphone17ProMax") || asset.hasPrefix("iphone18ProMax") {
            return asset.replacingOccurrences(of: "ProMax", with: "Pro")
        }
        if asset.hasPrefix("iphone16ProMax") {
            return asset.replacingOccurrences(of: "ProMax", with: "pro")
        }
        if asset.hasPrefix("iphone6sPlus") {
            return asset.replacingOccurrences(of: "6sPlus", with: "6s")
        }
        if asset.hasPrefix("iphone7Plus") {
            return asset.replacingOccurrences(of: "7Plus", with: "7")
        }
        if asset.hasPrefix("iphone8Plus") {
            return asset.replacingOccurrences(of: "8Plus", with: "8")
        }
        return asset
    }

    func loadSavedOrDetectDevice() {
        if isManualDeviceOverride, savedDeviceIndex >= 0 && savedDeviceIndex < catalog.count {
            let item = catalog[savedDeviceIndex]
            self.resolvedDeviceAsset = item.asset
            self.isDetecting = false
            return
        }

        refreshDeviceDetection(force: false)
    }

    func refreshDeviceDetection(force: Bool) {
        if !force, isManualDeviceOverride, savedDeviceIndex >= 0 && savedDeviceIndex < catalog.count {
            resolvedDeviceAsset = catalog[savedDeviceIndex].asset
            detectedCatalogIndex = savedDeviceIndex
            isDetecting = false
            return
        }

        isDetecting = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = detectRealDeviceAndColor()

            DispatchQueue.main.async {
                if isManualDeviceOverride, savedDeviceIndex >= 0 && savedDeviceIndex < catalog.count {
                    self.resolvedDeviceAsset = catalog[savedDeviceIndex].asset
                    self.isDetecting = false
                    return
                }

                self.detectedCatalogIndex = result.index
                self.detectedDeviceName = result.name
                self.resolvedDeviceAsset = result.asset
                self.savedDeviceIndex = -1
                self.debugDeviceIdentifier = result.asset ?? ""
                self.isDetecting = false
            }
        }
    }

    func detectRealDeviceAndColor() -> (index: Int?, name: String, asset: String?) {
        let machineID = fetchHardwareMachineID()
        let colorTokens = fetchAllDeviceColorTokens()

        if let targetEntryName = resolveExactCatalogName(machineID: machineID, colorTokens: colorTokens),
           let idx = catalog.firstIndex(where: { $0.name.caseInsensitiveCompare(targetEntryName) == .orderedSame }) {
            return (idx, catalog[idx].name, catalog[idx].asset)
        }

        if let modelName = modelFamilyName(for: machineID) {
            return (nil, modelName, nil)
        }
        return (nil, machineID.hasPrefix("iPhone") ? machineID : "iPhone", nil)
    }

    func fetchHardwareMachineID() -> String {
        if selectedExploit == .airlift || selectedExploit == .sparseRestore || selectedExploit == .bookRestore {
            let pairingPath = PairingController.pairingFilePath()
            if let data = try? Data(contentsOf: URL(fileURLWithPath: pairingPath)),
               let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
               let product = plist["ProductType"] as? String, !product.isEmpty {
                return product
            }
        }

        if let gestaltProduct = queryMobileGestalt("ProductType"), gestaltProduct.hasPrefix("iPhone") {
            return gestaltProduct
        }

        if let cachedProduct = readFromMobileGestaltCache(keys: ["ProductType", "h9jDsbgj7xIVeIQ8S3/X3Q"]), cachedProduct.hasPrefix("iPhone") {
            return cachedProduct
        }

        var size: Int = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        if size > 0 {
            var machine = [CChar](repeating: 0, count: size)
            sysctlbyname("hw.machine", &machine, &size, nil, 0)
            let str = String(cString: machine).trimmingCharacters(in: .whitespacesAndNewlines)
            if str.hasPrefix("iPhone") {
                return str
            }
        }

        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        let unameStr = mirror.children.reduce("") { id, el in
            guard let val = el.value as? Int8, val != 0 else { return id }
            return id + String(UnicodeScalar(UInt8(val)))
        }
        return unameStr
    }

    func fetchAllDeviceColorTokens() -> [String] {
        var tokens: [String] = []

        func appendToken(_ raw: String?) {
            guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  raw.lowercased() != "unknown" else { return }
            tokens.append(raw.lowercased())
        }

        if selectedExploit == .airlift || selectedExploit == .sparseRestore || selectedExploit == .bookRestore {
            let pairingPath = PairingController.pairingFilePath()
            if FileManager.default.fileExists(atPath: pairingPath) {
                if let data = try? Data(contentsOf: URL(fileURLWithPath: pairingPath)),
                   let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                    appendToken(plist["DeviceEnclosureColor"] as? String)
                    appendToken(plist["DeviceColor"] as? String)
                    if let num = plist["DeviceEnclosureColor"] as? NSNumber { appendToken(num.stringValue) }
                    if let num = plist["DeviceColor"] as? NSNumber { appendToken(num.stringValue) }
                }
            }
        }

        appendToken(queryMobileGestalt("DeviceEnclosureColor"))
        appendToken(queryMobileGestalt("DeviceColor"))

        appendToken(readFromMobileGestaltCache(keys: [
            "DeviceEnclosureColor",
            "DeviceColor",
            "4W7X4OWHjri5PGaAGsCWxw",
            "LwHRT0T+1nm1+A+j/R6QNw"
        ]))

        let plistSources: [(path: String, keys: [String])] = [
            ("/var/root/Library/Lockdown/data_ark.plist", [
                "com.apple.mobile.lockdown_cache-DeviceEnclosureColor",
                "com.apple.mobile.lockdown_cache-DeviceColor",
                "DeviceEnclosureColor",
                "DeviceColor"
            ]),
            ("/var/mobile/Library/Preferences/com.apple.purplebuddy.plist", [
                "SetupAssistantDeviceEnclosureColor",
                "SetupAssistantDeviceColor",
                "DeviceEnclosureColor",
                "DeviceColor"
            ])
        ]

        for source in plistSources {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: source.path)),
               let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                for key in source.keys {
                    if let str = plist[key] as? String {
                        appendToken(str)
                    } else if let num = plist[key] as? NSNumber {
                        appendToken(num.stringValue)
                    }
                }
            }
        }

        for ioVal in queryIOKitDeviceColors() {
            appendToken(ioVal)
        }

        return tokens
    }

    func queryMobileGestalt(_ key: String) -> String? {
        guard let handle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_LAZY) else { return nil }
        defer { dlclose(handle) }
        guard let sym = dlsym(handle, "MGCopyAnswer") else { return nil }

        typealias MGCopyAnswerFunc = @convention(c) (CFString) -> Unmanaged<CFTypeRef>?
        let mgCopyAnswer = unsafeBitCast(sym, to: MGCopyAnswerFunc.self)

        guard let unmanaged = mgCopyAnswer(key as CFString) else { return nil }
        let value = unmanaged.takeRetainedValue()

        if let str = value as? String {
            return str
        } else if let num = value as? NSNumber {
            return num.stringValue
        }
        return nil
    }

    func readFromMobileGestaltCache(keys: [String]) -> String? {
        let paths = [
            "/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist",
            "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist"
        ]

        for path in paths {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                continue
            }

            if let cacheExtra = plist["CacheExtra"] as? [String: Any] {
                for k in keys {
                    if let str = cacheExtra[k] as? String, !str.isEmpty { return str }
                    if let num = cacheExtra[k] as? NSNumber { return num.stringValue }
                }
                if let traits = cacheExtra["oPeik/9e8lQWMszEjbPzng"] as? [String: Any],
                   let desc = traits["ArtworkDeviceProductDescription"] as? String, !desc.isEmpty {
                    return desc
                }
            }

            for k in keys {
                if let str = plist[k] as? String, !str.isEmpty { return str }
                if let num = plist[k] as? NSNumber { return num.stringValue }
            }
        }
        return nil
    }

    func queryIOKitDeviceColors() -> [String] {
        var results: [String] = []
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return results }
        defer { dlclose(handle) }

        guard let fromPathSym = dlsym(handle, "IORegistryEntryFromPath"),
              let createPropSym = dlsym(handle, "IORegistryEntryCreateCFProperty"),
              let releaseSym = dlsym(handle, "IOObjectRelease") else {
            return results
        }

        typealias FromPathFunc = @convention(c) (mach_port_t, UnsafePointer<CChar>) -> mach_port_t
        typealias CreatePropFunc = @convention(c) (mach_port_t, CFString, CFAllocator?, UInt32) -> Unmanaged<CFTypeRef>?
        typealias ReleaseFunc = @convention(c) (mach_port_t) -> kern_return_t

        let ioFromPath = unsafeBitCast(fromPathSym, to: FromPathFunc.self)
        let ioCreateProp = unsafeBitCast(createPropSym, to: CreatePropFunc.self)
        let ioRelease = unsafeBitCast(releaseSym, to: ReleaseFunc.self)

        for treePath in ["IODeviceTree:/product", "IODeviceTree:/chosen"] {
            let entry = treePath.withCString { ioFromPath(0, $0) }
            guard entry != 0 else { continue }
            defer { _ = ioRelease(entry) }

            for propKey in ["device-color", "enclosure-color", "housing-color"] {
                if let unmanaged = ioCreateProp(entry, propKey as CFString, kCFAllocatorDefault, 0) {
                    let val = unmanaged.takeRetainedValue()
                    if let str = val as? String {
                        results.append(str)
                    } else if let data = val as? Data {
                        if let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters), !str.isEmpty {
                            results.append(str)
                        } else if let firstByte = data.first {
                            results.append("\(firstByte)")
                        }
                    } else if let num = val as? NSNumber {
                        results.append(num.stringValue)
                    }
                }
            }
        }
        return results
    }

    func modelFamilyName(for machineID: String) -> String? {
        switch machineID {
        case "iPhone8,1":
            return "iPhone 6s"
        case "iPhone8,2":
            return "iPhone 6s Plus"
        case "iPhone8,4":
            return "iPhone SE"
        case "iPhone9,1", "iPhone9,3":
            return "iPhone 7"
        case "iPhone9,2", "iPhone9,4":
            return "iPhone 7 Plus"
        case "iPhone10,1", "iPhone10,4":
            return "iPhone 8"
        case "iPhone10,2", "iPhone10,5":
            return "iPhone 8 Plus"
        case "iPhone10,3", "iPhone10,6":
            return "iPhone X"
        case "iPhone11,2":
            return "iPhone XS"
        case "iPhone11,4", "iPhone11,6":
            return "iPhone XS Max"
        case "iPhone11,8":
            return "iPhone XR"
        case "iPhone12,1":
            return "iPhone 11"
        case "iPhone12,3":
            return "iPhone 11 Pro"
        case "iPhone12,5":
            return "iPhone 11 Pro Max"
        case "iPhone12,8":
            return "iPhone SE (2nd Gen)"
        case "iPhone13,1":
            return "iPhone 12 mini"
        case "iPhone13,2":
            return "iPhone 12"
        case "iPhone13,3":
            return "iPhone 12 Pro"
        case "iPhone13,4":
            return "iPhone 12 Pro Max"
        case "iPhone14,4":
            return "iPhone 13 mini"
        case "iPhone14,5":
            return "iPhone 13"
        case "iPhone14,2":
            return "iPhone 13 Pro"
        case "iPhone14,3":
            return "iPhone 13 Pro Max"
        case "iPhone14,6":
            return "iPhone SE (3rd Gen)"
        case "iPhone14,7":
            return "iPhone 14"
        case "iPhone14,8":
            return "iPhone 14 Plus"
        case "iPhone15,2":
            return "iPhone 14 Pro"
        case "iPhone15,3":
            return "iPhone 14 Pro Max"
        case "iPhone15,4":
            return "iPhone 15"
        case "iPhone15,5":
            return "iPhone 15 Plus"
        case "iPhone16,1":
            return "iPhone 15 Pro"
        case "iPhone16,2":
            return "iPhone 15 Pro Max"
        case "iPhone17,3":
            return "iPhone 16"
        case "iPhone17,4":
            return "iPhone 16 Plus"
        case "iPhone17,5":
            return "iPhone 16e"
        case "iPhone17,1":
            return "iPhone 16 Pro"
        case "iPhone17,2":
            return "iPhone 16 Pro Max"
        case "iPhone18,3":
            return "iPhone 17"
        case "iPhone18,5":
            return "iPhone 17e"
        case "iPhone18,1":
            return "iPhone 17 Pro"
        case "iPhone18,2":
            return "iPhone 17 Pro Max"
        case "iPhone18,4":
            return "iPhone Air"
        case "iPhone19,2":
            return "iPhone 18 Pro"
        case "iPhone19,3", "iPhone19,7":
            return "iPhone 18 Pro Max"
        case "iPhone19,4":
            return "iPhone Duo"
        default:
            return nil
        }
    }

    func resolveExactCatalogName(machineID: String, colorTokens: [String]) -> String? {
        guard let family = modelFamilyName(for: machineID), !colorTokens.isEmpty else { return nil }
        let combined = colorTokens.joined(separator: " ")
        let primaryCode = colorTokens.first(where: { ["1", "2", "3", "4", "5", "6", "7", "8", "9"].contains($0) }) ?? ""
        let recognizedColorWords = [
            "black", "white", "silver", "gray", "grey", "graphite", "gold", "rose", "pink", "red",
            "blue", "green", "purple", "yellow", "midnight", "starlight", "coral", "orange", "teal",
            "ultramarine", "lavender", "natural", "desert", "titanium", "jet", "pacific", "sierra", "#"
        ]
        guard recognizedColorWords.contains(where: { combined.contains($0) }) else { return nil }

        func hasAny(_ words: [String]) -> Bool {
            for w in words {
                if combined.contains(w) { return true }
            }
            return false
        }

        switch family {
        case "iPhone 6s", "iPhone 6s Plus", "iPhone SE":
            if primaryCode == "2" || hasAny(["silver", "white"]) { return "\(family) Silver" }
            if primaryCode == "3" || hasAny(["gold"]) { return "\(family) Gold" }
            if primaryCode == "4" || hasAny(["rose", "pink"]) { return "\(family) Rose Gold" }
            return "\(family) Space Gray"

        case "iPhone SE (2nd Gen)":
            if primaryCode == "2" || hasAny(["white", "silver"]) { return "iPhone SE (2nd Gen) White" }
            if primaryCode == "3" || hasAny(["red"]) { return "iPhone SE (2nd Gen) PRODUCT(RED)" }
            return "iPhone SE (2nd Gen) Black"

        case "iPhone SE (3rd Gen)":
            if primaryCode == "2" || hasAny(["starlight", "white", "silver"]) { return "iPhone SE (3rd Gen) Starlight" }
            if primaryCode == "3" || hasAny(["red"]) { return "iPhone SE (3rd Gen) PRODUCT(RED)" }
            return "iPhone SE (3rd Gen) Midnight"

        case "iPhone 7", "iPhone 7 Plus":
            if primaryCode == "2" || hasAny(["silver", "white"]) { return "\(family) Silver" }
            if primaryCode == "3" || hasAny(["gold"]) { return "\(family) Gold" }
            if primaryCode == "4" || hasAny(["rose", "pink"]) { return "\(family) Rose Gold" }
            if primaryCode == "5" || hasAny(["red"]) { return "\(family) PRODUCT(RED)" }
            if primaryCode == "7" || hasAny(["jet"]) { return "\(family) Jet Black" }
            return "\(family) Black"

        case "iPhone 8", "iPhone 8 Plus":
            if primaryCode == "2" || hasAny(["silver", "white"]) { return "\(family) Silver" }
            if primaryCode == "3" || hasAny(["gold"]) { return "\(family) Gold" }
            if primaryCode == "4" || hasAny(["red"]) { return "\(family) PRODUCT(RED)" }
            return "\(family) Space Gray"

        case "iPhone X":
            if primaryCode == "2" || hasAny(["silver", "white"]) { return "iPhone X Silver" }
            return "iPhone X Space Gray"

        case "iPhone XS", "iPhone XS Max":
            if primaryCode == "2" || hasAny(["silver", "white", "#e4e4e2", "#e3e4e5", "#f2f1ed"]) {
                return "\(family) Silver"
            }
            if primaryCode == "3" || hasAny(["gold"]) {
                return "\(family) Gold"
            }
            return "\(family) Space Gray"

        case "iPhone XR":
            if primaryCode == "2" || hasAny(["white", "silver", "#f9f6ef"]) { return "iPhone XR White" }
            if primaryCode == "3" || hasAny(["red", "#a5282c"]) { return "iPhone XR PRODUCT(RED)" }
            if primaryCode == "4" || hasAny(["yellow", "#f9e569"]) { return "iPhone XR Yellow" }
            if primaryCode == "5" || hasAny(["coral", "orange", "#ee7762"]) { return "iPhone XR Coral" }
            if primaryCode == "6" || hasAny(["blue", "#48aee6"]) { return "iPhone XR Blue" }
            return "iPhone XR Black"

        case "iPhone 11":
            if primaryCode == "2" || hasAny(["white", "#f9f6ef"]) { return "iPhone 11 White" }
            if primaryCode == "3" || hasAny(["red", "#ba0c2f"]) { return "iPhone 11 PRODUCT(RED)" }
            if primaryCode == "4" || hasAny(["yellow", "#ffe681"]) { return "iPhone 11 Yellow" }
            if primaryCode == "5" || hasAny(["green", "#aee1cd"]) { return "iPhone 11 Green" }
            if primaryCode == "6" || hasAny(["purple", "lavender", "#d1cdda"]) { return "iPhone 11 Purple" }
            return "iPhone 11 Black"

        case "iPhone 11 Pro", "iPhone 11 Pro Max":
            if primaryCode == "2" || hasAny(["silver", "white", "#ebebe3"]) { return "\(family) Silver" }
            if primaryCode == "3" || hasAny(["gold", "#fbd7bd"]) { return "\(family) Gold" }
            if primaryCode == "4" || hasAny(["green", "alpine", "midnight green", "#4e5851"]) { return "\(family) Alpine Green" }
            return "\(family) Space Gray"

        case "iPhone 12", "iPhone 12 mini":
            if primaryCode == "2" || hasAny(["white", "#f6f2ef"]) { return "\(family) White" }
            if primaryCode == "3" || hasAny(["red", "#dc3d32"]) { return "\(family) PRODUCT(RED)" }
            if primaryCode == "4" || hasAny(["green", "#dbf1da"]) { return "\(family) Green" }
            if primaryCode == "5" || hasAny(["black"]) { return "\(family) Black" }
            if primaryCode == "6" || hasAny(["purple", "#b7afe6"]) { return "\(family) Purple" }
            return "\(family) Blue"

        case "iPhone 12 Pro", "iPhone 12 Pro Max":
            if primaryCode == "2" || hasAny(["silver", "white", "#e3e4df"]) { return "\(family) Silver" }
            if primaryCode == "3" || hasAny(["gold", "#fcebd3"]) { return "\(family) Gold" }
            if primaryCode == "4" || hasAny(["blue", "pacific", "#2d4e5c"]) { return "\(family) Pacific Blue" }
            return "\(family) Graphite"

        case "iPhone 13", "iPhone 13 mini":
            if primaryCode == "2" || hasAny(["starlight", "white", "#faf6f2"]) { return "\(family) Starlight" }
            if primaryCode == "3" || hasAny(["red", "#bf0013"]) { return "\(family) PRODUCT(RED)" }
            if primaryCode == "4" || hasAny(["blue", "#276787"]) { return "\(family) Blue" }
            if primaryCode == "5" || hasAny(["pink", "#faddd7"]) { return "\(family) Pink" }
            if primaryCode == "6" || hasAny(["green", "#394c38"]) { return "\(family) Green" }
            return "\(family) Midnight"

        case "iPhone 13 Pro", "iPhone 13 Pro Max":
            if primaryCode == "2" || hasAny(["silver", "white", "#f1f2ed"]) { return "\(family) Silver" }
            if primaryCode == "3" || hasAny(["gold", "#fae7cf"]) { return "\(family) Gold" }
            if primaryCode == "4" || hasAny(["blue", "sierra", "#9bb5ce"]) { return "\(family) Sierra Blue" }
            if primaryCode == "5" || hasAny(["green", "alpine", "#576856"]) { return "\(family) Alpine Green" }
            return "\(family) Graphite"

        case "iPhone 14", "iPhone 14 Plus":
            if primaryCode == "2" || hasAny(["starlight", "white"]) { return "\(family) Starlight" }
            if primaryCode == "3" || hasAny(["red", "#fc0324"]) { return "\(family) PRODUCT(RED)" }
            if primaryCode == "4" || hasAny(["blue", "#a0b4c7"]) { return "\(family) Blue" }
            if primaryCode == "5" || hasAny(["purple", "#e6ddeb"]) { return "\(family) Purple" }
            if primaryCode == "6" || hasAny(["yellow", "#f9e479"]) { return "\(family) Yellow" }
            return "\(family) Midnight"

        case "iPhone 14 Pro", "iPhone 14 Pro Max":
            if primaryCode == "2" || hasAny(["silver", "white", "#f0f2f2"]) { return "\(family) Silver" }
            if primaryCode == "3" || hasAny(["gold", "#f4e8ce"]) { return "\(family) Gold" }
            if primaryCode == "4" || hasAny(["purple", "deep purple", "#594f63"]) { return "\(family) Deep Purple" }
            return "\(family) Space Black"

        case "iPhone 15", "iPhone 15 Plus":
            if primaryCode == "2" || hasAny(["blue", "#d5dde0"]) { return "\(family) Blue" }
            if primaryCode == "3" || hasAny(["green", "#d0d9ca"]) { return "\(family) Green" }
            if primaryCode == "4" || hasAny(["yellow", "#ece6c6"]) { return "\(family) Yellow" }
            if primaryCode == "5" || hasAny(["pink", "#ebd3d4"]) { return "\(family) Pink" }
            return "\(family) Black"

        case "iPhone 15 Pro", "iPhone 15 Pro Max":
            if primaryCode == "2" || hasAny(["white", "silver", "#f2f1ed"]) { return "\(family) White Titanium" }
            if primaryCode == "3" || hasAny(["blue", "#3d4552"]) { return "\(family) Blue Titanium" }
            if primaryCode == "4" || hasAny(["natural", "gray", "grey", "#beb8ae"]) { return "\(family) Natural Titanium" }
            return "\(family) Black Titanium"

        case "iPhone 16", "iPhone 16 Plus":
            if primaryCode == "2" || hasAny(["white", "silver", "#fafafa"]) { return "\(family) White" }
            if primaryCode == "3" || hasAny(["pink", "#f2adda"]) { return "\(family) Pink" }
            if primaryCode == "4" || hasAny(["teal", "green", "#b0d4d2"]) { return "\(family) Teal" }
            if primaryCode == "5" || hasAny(["ultramarine", "blue", "#9baff6"]) { return "\(family) Ultramarine" }
            return "\(family) Black"

        case "iPhone 16e", "iPhone 17e":
            if primaryCode == "2" || hasAny(["white", "silver"]) { return "\(family) White" }
            return "\(family) Black"

        case "iPhone 16 Pro", "iPhone 16 Pro Max":
            if primaryCode == "2" || hasAny(["white", "silver", "#f2f1ed"]) { return "\(family) White Titanium" }
            if primaryCode == "3" || hasAny(["desert", "gold", "#bfa48f"]) { return "\(family) Desert Titanium" }
            if primaryCode == "4" || hasAny(["natural", "gray", "grey", "#c2bcb2"]) { return "\(family) Natural Titanium" }
            return "\(family) Black Titanium"

        case "iPhone 17":
            if primaryCode == "2" || hasAny(["white", "silver"]) { return "iPhone 17 White" }
            if primaryCode == "3" || hasAny(["blue"]) { return "iPhone 17 Blue" }
            if primaryCode == "4" || hasAny(["green"]) { return "iPhone 17 Green" }
            if primaryCode == "5" || hasAny(["lavender", "purple", "pink"]) { return "iPhone 17 Lavender" }
            if primaryCode == "6" || hasAny(["orange", "cosmic", "coral"]) { return "iPhone 17 Cosmic Orange" }
            return "iPhone 17 Black"

        case "iPhone 17 Pro", "iPhone 17 Pro Max":
            if primaryCode == "2" || hasAny(["silver", "white", "natural"]) { return "\(family) Silver" }
            if primaryCode == "3" || hasAny(["orange", "cosmic"]) { return "\(family) Cosmic Orange" }
            return "\(family) Blue"

        case "iPhone Air":
            if primaryCode == "2" || hasAny(["white", "silver"]) { return "iPhone Air White" }
            if primaryCode == "3" || hasAny(["blue"]) { return "iPhone Air Blue" }
            if primaryCode == "4" || hasAny(["gold", "desert", "starlight"]) { return "iPhone Air Gold" }
            return "iPhone Air Black"

        case "iPhone 18 Pro", "iPhone 18 Pro Max":
            if primaryCode == "2" || hasAny(["silver", "white", "natural"]) { return "\(family) Silver" }
            if primaryCode == "3" || hasAny(["blue"]) { return "\(family) Blue" }
            return "\(family) Black"

        case "iPhone Duo":
            if primaryCode == "2" || hasAny(["silver", "white"]) { return "iPhone Duo Silver" }
            return "iPhone Duo Black"

        default:
            return nil
        }
    }
}
