import AVFoundation
import Foundation
import Testing
import UIKit
@testable import Fitter

@MainActor struct ShotTests {
    private let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 15, hour: 12))!

    @Test func oneTilePerDay() {
        let photo = Data([1]), a = BodyShot(date: noon, image: photo, video: photo), b = BodyShot(date: noon.addingTimeInterval(60), image: photo), c = BodyShot(date: noon.addingTimeInterval(-86400), image: photo)
        let days = ShotDay.group([c, b, a])
        #expect(days.map(\.shots.count) == [2, 1])
        #expect(days[0].shots[0] === a && days[0].cover === b, "A photo before a video")
        #expect(days[0].summary == "1 photo, 1 video" && days[1].summary == "1 photo")
        #expect(ShotDay.group([]).isEmpty)
    }

    @Test func onePrimaryPerDay() {
        let d = Data([1]), video = BodyShot(date: noon, image: d, video: d), a = BodyShot(date: noon.addingTimeInterval(1), image: d), b = BodyShot(date: noon.addingTimeInterval(2), image: d)
        let day = ShotDay.group([a, b, video])[0]
        #expect(day.primary === a, "The first photo until you choose")
        day.choose(b)
        #expect(day.primary === b && day.cover === b && day.shots.count(where: \.primary) == 1)
        day.choose(a)
        #expect(day.primary === a && !b.primary)
        let clips = ShotDay.group([video])[0]
        #expect(clips.primary == nil && clips.cover === video, "A video is never compared")
    }

    @Test func videoFilesGetTheRightEnding() {
        #expect(PhotoSaver.suffix(Data([0, 0, 0, 20]) + Data("ftypqt  ".utf8)) == "mov")
        #expect(PhotoSaver.suffix(Data([0, 0, 0, 20]) + Data("ftypmp42".utf8)) == "mp4" && PhotoSaver.suffix(Data()) == "mp4")
    }

    @Test func addingToAnEarlierDayStaysThere() {
        let cal = Calendar.current, old = noon.addingTimeInterval(-3 * 86400)
        #expect(ShotDay.stamp(for: noon, after: nil, now: noon) == noon)
        #expect(ShotDay.stamp(for: old, after: old, now: noon) == old.addingTimeInterval(1))
        let late = cal.startOfDay(for: old).addingTimeInterval(86399)
        #expect(cal.isDate(ShotDay.stamp(for: old, after: late, now: noon), inSameDayAs: old))
    }

    @Test func videoIsShrunkAndStillPlays() async throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1920, AVVideoHeightKey: 1080])
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 1920, kCVPixelBufferHeightKey as String: 1080])
        w.add(input); w.startWriting(); w.startSession(atSourceTime: .zero)
        for i in 0..<20 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var b: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try #require(pixels.pixelBufferPool), &b)
            pixels.append(try #require(b), withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 10))
        }
        input.markAsFinished(); await w.finishWriting()
        let small = try #require(await url.compactVideo())
        let out = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        try small.write(to: out)
        defer { try? FileManager.default.removeItem(at: out) }
        let asset = AVURLAsset(url: out), track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.naturalSize).height <= 720)
        #expect(abs(try await asset.load(.duration).seconds - 2) < 0.3, "Nothing is cut off")
        #expect(await out.firstFrame() != nil)
        #expect(await URL.temporaryDirectory.appending(path: "nothing.mov").compactVideo() == nil)
    }
}
