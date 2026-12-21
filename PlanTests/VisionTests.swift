import XCTest
import UIKit
@testable import Plan

final class VisionTests: XCTestCase {

    func testSettingsVisionDefaultsAndCompat() throws {
        let old = "{\"autoWriteNative\":true}"
        let s = try JSONDecoder().decode(Settings.self, from: Data(old.utf8))
        XCTAssertEqual(s.aiVisionModel, "")
        XCTAssertEqual(s.aiVisionBaseURL, "")
        var s2 = Settings()
        s2.aiVisionModel = "qwen-vl-max"
        s2.aiVisionBaseURL = "https://dashscope.aliyuncs.com/compatible-mode/v1"
        let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s2))
        XCTAssertEqual(back, s2)
    }

    func testCompressImageForAI() {
        let size = CGSize(width: 2000, height: 1000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let img = renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
        guard let data = AIService.compressImageForAI(img) else {
            XCTFail("compress failed")
            return
        }
        XCTAssertGreaterThan(data.count, 1000)
        XCTAssertLessThan(data.count, 2_000_000)
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8])
        let out = UIImage(data: data)
        XCTAssertNotNil(out)
        XCTAssertEqual(out?.size.width ?? 0, 1280, accuracy: 1)
        XCTAssertEqual(out?.size.height ?? 0, 640, accuracy: 1)
    }

    func testCompressSmallImageKeepsSize() {
        let size = CGSize(width: 300, height: 200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let img = renderer.image { ctx in
            UIColor.blue.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
        guard let data = AIService.compressImageForAI(img), let out = UIImage(data: data) else {
            XCTFail("compress failed")
            return
        }
        XCTAssertEqual(out.size.width, 300, accuracy: 1)
        XCTAssertEqual(out.size.height, 200, accuracy: 1)
    }

    func testCompressInvalidImage() {
        XCTAssertNil(AIService.compressImageForAI(UIImage()))
    }

    func testVisionContentPartsSingleImage() {
        let parts = AIService.visionContentParts(images: [Data([0xFF, 0xD8, 0x01])], text: "看看这张")
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0]["type"] as? String, "text")
        XCTAssertEqual(parts[0]["text"] as? String, "看看这张")
        XCTAssertEqual(parts[1]["type"] as? String, "image_url")
        let url = (parts[1]["image_url"] as? [String: Any])?["url"] as? String ?? ""
        XCTAssertTrue(url.hasPrefix("data:image/jpeg;base64,"))
        XCTAssertTrue(url.hasSuffix(Data([0xFF, 0xD8, 0x01]).base64EncodedString()))
    }

    func testVisionContentPartsMultipleImagesKeepOrder() {
        let a = Data([0x01, 0x02])
        let b = Data([0x03, 0x04, 0x05])
        let c = Data([0x06])
        let parts = AIService.visionContentParts(images: [a, b, c], text: "三张一起看")
        // 1 段文字 + 3 张图
        XCTAssertEqual(parts.count, 4)
        XCTAssertEqual(parts[0]["type"] as? String, "text")
        let expected = [a, b, c].map { "data:image/jpeg;base64,\($0.base64EncodedString())" }
        for i in 0..<3 {
            XCTAssertEqual(parts[i + 1]["type"] as? String, "image_url")
            let url = (parts[i + 1]["image_url"] as? [String: Any])?["url"] as? String ?? ""
            XCTAssertEqual(url, expected[i])
        }
    }
}
