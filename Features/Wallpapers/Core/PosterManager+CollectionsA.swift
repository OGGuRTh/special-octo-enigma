import AirliftFFI
import Compression
import SwiftUI
import UIKit

extension PosterManager {
    func startContinuousPurgeLoop() {
        stopContinuousPurgeLoop()
        DispatchQueue.main.async { self.isContinuousPurgeActive = true }

        var workItem: DispatchWorkItem?
        workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            while !(workItem?.isCancelled ?? true) {
                self.executeTotalWallpaperPurge()
                usleep(100_000)
            }
        }
        self.purgeWorkItem = workItem
        if let wi = workItem { purgeQueue.async(execute: wi) }
    }

    func stopContinuousPurgeLoop() {
        purgeWorkItem?.cancel()
        purgeWorkItem = nil
        DispatchQueue.main.async { self.isContinuousPurgeActive = false }
    }
}


