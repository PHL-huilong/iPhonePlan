import Foundation
import AVFoundation
import CoreTransferable
import UIKit
import UniformTypeIdentifiers

/// 从相册选出来的视频文件（PhotosPicker 用）：拷到临时目录，交给 AVFoundation 抽帧
struct PickedVideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("plan-video-\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedVideoFile(url: dest)
        }
    }
}

/// AI 页发视频用：只接受 1 分钟以内的视频，把它均匀截成几帧画面（JPEG 压缩后）发给视觉模型。
/// 说明：只提取画面、不提取声音（模型收不到音频）。
enum VideoFrames {

    /// 允许的最长视频时长（秒）
    static let maxDuration: Double = 60
    /// 60.0 秒整的边界留一点余量
    static let durationTolerance: Double = 0.5
    /// 最多截多少帧
    static let defaultMaxFrames: Int = 8

    static func isWithinLimit(_ seconds: Double) -> Bool {
        seconds.isFinite && seconds > 0.05 && seconds <= maxDuration + durationTolerance
    }

    /// 在视频时长内均匀取几个时间点（秒）：约每 5 秒一帧，最多 maxFrames 帧
    static func frameTimes(duration: Double, maxFrames: Int = defaultMaxFrames) -> [Double] {
        guard duration.isFinite, duration > 0.05, maxFrames > 0 else { return [] }
        let count = min(maxFrames, max(1, Int(ceil(duration / 5.0))))
        return (0..<count).map { i in
            let t = duration * (Double(i) + 0.5) / Double(count)
            return min(max(0, t), max(0, duration - 0.05))
        }
    }

    /// 视频时长（秒）；读不出来返回 0
    static func duration(of url: URL) async -> Double {
        let asset = AVURLAsset(url: url)
        guard let d = try? await asset.load(.duration) else { return 0 }
        let s = CMTimeGetSeconds(d)
        return s.isFinite ? max(0, s) : 0
    }

    /// 均匀抽帧，返回压缩好的 UIImage（按时间顺序）
    static func extractFrames(from url: URL, maxFrames: Int = defaultMaxFrames, maxSide: CGFloat = 1024) async -> [UIImage] {
        let asset = AVURLAsset(url: url)
        let dur = await duration(of: url)
        guard isWithinLimit(dur) else { return [] }
        let times = frameTimes(duration: dur, maxFrames: maxFrames)
        guard !times.isEmpty else { return [] }

        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)
        gen.maximumSize = CGSize(width: maxSide, height: maxSide)

        var frames: [UIImage] = []
        for t in times {
            let cm = CMTime(seconds: t, preferredTimescale: 600)
            if let result = try? await gen.image(at: cm) {
                let ui = UIImage(cgImage: result.image)
                if let jpeg = AIService.compressImageForAI(ui, maxSide: maxSide, quality: 0.7),
                   let back = UIImage(data: jpeg) {
                    frames.append(back)
                }
            }
        }
        return frames
    }
}
