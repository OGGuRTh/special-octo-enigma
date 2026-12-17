import Foundation



enum FontPatcher {


    static func canPatch(data: Data) -> Bool {
        let bytes = [UInt8](data)
        guard bytes.count > 12 else { return false }
        let validSignatures: Set<UInt32> = [0x00010000, 0x74727565, 0x4F54544F, 0x74797031]
        guard validSignatures.contains(readUInt32(from: bytes, at: 0)) else { return false }
        let numTables = Int(bytes[4]) << 8 | Int(bytes[5])
        guard numTables > 0, 12 + numTables * 16 <= bytes.count else { return false }

        for index in 0..<numTables {
            let record = 12 + index * 16
            guard String(bytes: bytes[record..<(record + 4)], encoding: .ascii) == "name" else { continue }
            let offset = readUInt32(from: bytes, at: record + 8)
            let length = readUInt32(from: bytes, at: record + 12)
            guard length >= 6, UInt64(offset) + UInt64(length) <= UInt64(bytes.count) else { return false }
            return true
        }
        return false
    }



    static func patch(data: Data) -> Data {
        globallogger.log("FontPatcher: Запуск анализа бинарного файла шрифта...")
        var bytes = [UInt8](data)
        guard bytes.count > 12 else {
            globallogger.log("FontPatcher Ошибка: Размер файла слишком мал.")
            return data
        }


        let sfntVersion = readUInt32(from: bytes, at: 0)
        let validSignatures: Set<UInt32> = [0x00010000, 0x74727565, 0x4F54544F, 0x74797031]
        guard validSignatures.contains(sfntVersion) else {
            globallogger.log("FontPatcher: неподдерживаемый формат шрифта (сигнатура 0x\(String(sfntVersion, radix: 16))).")
            return data
        }

        let numTables = Int(bytes[4]) << 8 | Int(bytes[5])
        guard numTables > 0, 12 + (numTables * 16) <= bytes.count else {
            globallogger.log("FontPatcher Ошибка: Некорректная таблица шрифта.")
            return data
        }

        var nameTableIndex: Int?
        var nameTableOffset: Int?
        var nameTableLength: Int?

        var headTableIndex: Int?
        var headTableOffset: Int?
        var headTableLength: Int?

        for i in 0..<numTables {
            let recordOffset = 12 + i * 16
            guard recordOffset + 16 <= bytes.count else { break }

            let tag = String(bytes: bytes[recordOffset..<recordOffset + 4], encoding: .ascii)
            let tableOffset = Int(readUInt32(from: bytes, at: recordOffset + 8))
            let tableLength = Int(readUInt32(from: bytes, at: recordOffset + 12))

            if tag == "name" {
                nameTableIndex = i
                nameTableOffset = tableOffset
                nameTableLength = tableLength
            } else if tag == "head" {
                headTableIndex = i
                headTableOffset = tableOffset
                headTableLength = tableLength
            }
        }

        guard let nameOffset = nameTableOffset,
              let nameLen = nameTableLength,
              nameOffset >= 0,
              nameLen >= 6,
              nameOffset + nameLen <= bytes.count else {
            globallogger.log("FontPatcher Ошибка: Таблица 'name' не найдена.")
            return data
        }

        let nameCount = Int(bytes[nameOffset + 2]) << 8 | Int(bytes[nameOffset + 3])
        let stringStorageOffset = nameOffset + (Int(bytes[nameOffset + 4]) << 8 | Int(bytes[nameOffset + 5]))
        guard stringStorageOffset <= bytes.count else {
            globallogger.log("FontPatcher Ошибка: Некорректное смещение строк в таблице 'name'.")
            return data
        }

        var patchedRecords = 0

        for j in 0..<nameCount {
            let recOffset = nameOffset + 6 + (j * 12)
            guard recOffset + 12 <= bytes.count else { break }

            let platformID = UInt16(bytes[recOffset]) << 8 | UInt16(bytes[recOffset + 1])
            let nameID = UInt16(bytes[recOffset + 6]) << 8 | UInt16(bytes[recOffset + 7])
            let strLength = Int(bytes[recOffset + 8]) << 8 | Int(bytes[recOffset + 9])
            let strOffset = Int(bytes[recOffset + 10]) << 8 | Int(bytes[recOffset + 11])


            guard nameID == 1 || nameID == 4 || nameID == 6 else { continue }

            let absStrPos = stringStorageOffset + strOffset
            guard absStrPos >= 0, strLength > 0, absStrPos + strLength <= bytes.count else { continue }

            let isUnicodeEncoding = (platformID == 0 || platformID == 3)
            let targetString = (nameID == 6) ? "SFUI-Regular" : ".AppleSystemUIFont"

            if isUnicodeEncoding {
                var utf16Bytes = [UInt8]()
                utf16Bytes.reserveCapacity(targetString.utf16.count * 2)
                for scalar in targetString.utf16 {
                    utf16Bytes.append(UInt8((scalar >> 8) & 0xFF))
                    utf16Bytes.append(UInt8(scalar & 0xFF))
                }

                let writeLen = min(utf16Bytes.count, strLength)
                for k in 0..<writeLen {
                    bytes[absStrPos + k] = utf16Bytes[k]
                }
                for padIdx in writeLen..<strLength {
                    bytes[absStrPos + padIdx] = 0x00
                }
                patchedRecords += 1
            } else {
                let asciiBytes = Array(targetString.utf8)
                let writeLen = min(asciiBytes.count, strLength)
                for k in 0..<writeLen {
                    bytes[absStrPos + k] = asciiBytes[k]
                }
                for padIdx in writeLen..<strLength {
                    bytes[absStrPos + padIdx] = 0x00
                }
                patchedRecords += 1
            }
        }


        if let nIdx = nameTableIndex, let nOff = nameTableOffset, let nLen = nameTableLength {
            let newChecksum = calculateTableChecksum(bytes: bytes, offset: nOff, length: nLen)
            writeUInt32(to: &bytes, at: 12 + nIdx * 16 + 4, value: newChecksum)
        }


        if let hIdx = headTableIndex,
           let hOff = headTableOffset,
           let hLen = headTableLength,
           hOff >= 0,
           hOff + 12 <= bytes.count,
           hOff + hLen <= bytes.count {
            bytes[hOff + 8] = 0
            bytes[hOff + 9] = 0
            bytes[hOff + 10] = 0
            bytes[hOff + 11] = 0

            let headChecksum = calculateTableChecksum(bytes: bytes, offset: hOff, length: hLen)
            writeUInt32(to: &bytes, at: 12 + hIdx * 16 + 4, value: headChecksum)


            var totalSum: UInt32 = 0
            let paddedTotal = ((bytes.count + 3) / 4) * 4
            for idx in stride(from: 0, to: paddedTotal, by: 4) {
                let b0 = UInt32(idx < bytes.count ? bytes[idx] : 0)
                let b1 = UInt32(idx + 1 < bytes.count ? bytes[idx + 1] : 0)
                let b2 = UInt32(idx + 2 < bytes.count ? bytes[idx + 2] : 0)
                let b3 = UInt32(idx + 3 < bytes.count ? bytes[idx + 3] : 0)
                totalSum = totalSum &+ ((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
            }

            let adjustment: UInt32 = 0xB1B0AFBA &- totalSum
            bytes[hOff + 8] = UInt8((adjustment >> 24) & 0xFF)
            bytes[hOff + 9] = UInt8((adjustment >> 16) & 0xFF)
            bytes[hOff + 10] = UInt8((adjustment >> 8) & 0xFF)
            bytes[hOff + 11] = UInt8(adjustment & 0xFF)
        }

        globallogger.log("FontPatcher: обновлено записей name — \(patchedRecords); контрольные суммы пересчитаны.")
        return Data(bytes)
    }
}



private extension FontPatcher {
    static func readUInt32(from bytes: [UInt8], at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= bytes.count else { return 0 }
        return (UInt32(bytes[offset]) << 24) |
              (UInt32(bytes[offset + 1]) << 16) |
              (UInt32(bytes[offset + 2]) << 8) |
              UInt32(bytes[offset + 3])
    }

    static func writeUInt32(to bytes: inout [UInt8], at offset: Int, value: UInt32) {
        guard offset >= 0, offset + 4 <= bytes.count else { return }
        bytes[offset] = UInt8((value >> 24) & 0xFF)
        bytes[offset + 1] = UInt8((value >> 16) & 0xFF)
        bytes[offset + 2] = UInt8((value >> 8) & 0xFF)
        bytes[offset + 3] = UInt8(value & 0xFF)
    }

    static func calculateTableChecksum(bytes: [UInt8], offset: Int, length: Int) -> UInt32 {
        var sum: UInt32 = 0
        let safeLength = max(0, min(length, bytes.count - offset))
        let paddedLength = ((safeLength + 3) / 4) * 4
        for i in stride(from: 0, to: paddedLength, by: 4) {
            let b0 = UInt32(offset + i < bytes.count ? bytes[offset + i] : 0)
            let b1 = UInt32(offset + i + 1 < bytes.count ? bytes[offset + i + 1] : 0)
            let b2 = UInt32(offset + i + 2 < bytes.count ? bytes[offset + i + 2] : 0)
            let b3 = UInt32(offset + i + 3 < bytes.count ? bytes[offset + i + 3] : 0)
            sum = sum &+ ((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
        }
        return sum
    }
}
