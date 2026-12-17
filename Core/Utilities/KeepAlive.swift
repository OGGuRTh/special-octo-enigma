






import AVFoundation

private var kaplayer: AVAudioPlayer?
var kaenabled = false

func toggleka() {
    if kaenabled {
        kaplayer?.stop()
        kaplayer = nil
        kaenabled = false
        globallogger.log("(ka) Фоновый режим отключён.")
        
        return
    }
    
    do {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setActive(true)
    } catch {
        globallogger.log("(ka) Ошибка аудиосеанса фонового режима: \(Logger.russianDescription(of: error))")
        return
    }

    let fileurl = getwavurl()
    
    if !FileManager.default.fileExists(atPath: fileurl.path) {
        makesilentwav(at: fileurl)
    }
    
    do {
        kaplayer = try AVAudioPlayer(contentsOf: fileurl)
        kaplayer?.numberOfLoops = -1
        kaplayer?.volume = 0.0
        kaplayer?.prepareToPlay()
        kaplayer?.play()
        kaenabled = true
        globallogger.log("(ka) Фоновый режим включён.")
    } catch {
        globallogger.log("(ka) Ошибка аудио в фоновом режиме: \(Logger.russianDescription(of: error))")
    }
}

private func getwavurl() -> URL {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    return docs.appendingPathComponent("silent.wav")
}

private func makesilentwav(at url: URL) {
    let samplerate = 44100
    let duration = 1
    let numsamples = samplerate * duration
    
    var wavdata = Data()
    
    let byterate = samplerate * 2
    let blockalign: UInt16 = 2
    let datasize = numsamples * 2
    let chunksize = 36 + datasize
    
    func append<T: FixedWidthInteger>(_ value: T) {
        var littleEndianValue = value.littleEndian
        withUnsafeBytes(of: &littleEndianValue) { bytes in
            wavdata.append(contentsOf: bytes)
        }
    }
    
    wavdata.append(Data("RIFF".utf8))
    append(UInt32(chunksize))
    wavdata.append(Data("WAVE".utf8))
    
    wavdata.append(Data("fmt ".utf8))
    append(UInt32(16))
    append(UInt16(1))
    append(UInt16(1))
    append(UInt32(samplerate))
    append(UInt32(byterate))
    append(blockalign)
    append(UInt16(16))
    
    wavdata.append(Data("data".utf8))
    append(UInt32(datasize))
    
    wavdata.append(Data(count: datasize))
    
    try? wavdata.write(to: url)
}
