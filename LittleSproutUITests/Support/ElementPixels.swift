import XCTest

/// LS-685：截圖像素量測——占最多的亮度當底色，離它最遠的像素當字墨。
struct ElementPixels {
    struct RGB: CustomStringConvertible {
        let red: UInt8
        let green: UInt8
        let blue: UInt8

        var luminance: Double {
            func linear(_ value: UInt8) -> Double {
                let channel = Double(value) / 255
                return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        var description: String { String(format: "#%02X%02X%02X", red, green, blue) }
    }

    private var pixels: [RGB] = []
    private(set) var background = 0.0

    /// `rect` 以 point 為單位。
    init?(_ shot: UIImage, in rect: CGRect) {
        let pixelRect = rect.applying(CGAffineTransform(scaleX: shot.scale, y: shot.scale)).integral
        guard pixelRect.width > 0, pixelRect.height > 0,
              let cropped = shot.cgImage?.cropping(to: pixelRect),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        var bytes = [UInt8](repeating: 0, count: cropped.width * cropped.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: cropped.width, height: cropped.height, bitsPerComponent: 8,
                bytesPerRow: cropped.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
            return true
        }
        guard drawn else { return nil }
        pixels = stride(from: 0, to: bytes.count, by: 4).map {
            RGB(red: bytes[$0], green: bytes[$0 + 1], blue: bytes[$0 + 2])
        }
        var histogram = [Int: Int]()
        for pixel in pixels {
            histogram[Int(pixel.luminance * 100), default: 0] += 1
        }
        guard let mode = histogram.max(by: { $0.value < $1.value })?.key else { return nil }
        let inMode = pixels.map(\.luminance).filter { Int($0 * 100) == mode }
        background = inMode.reduce(0, +) / Double(inMode.count)
    }

    private func contrast(_ luminance: Double) -> Double {
        (max(luminance, background) + 0.05) / (min(luminance, background) + 0.05)
    }

    var farthestFromBackground: RGB? {
        pixels.max { contrast($0.luminance) < contrast($1.luminance) }
    }

    var bestContrast: Double {
        farthestFromBackground.map { contrast($0.luminance) } ?? 1
    }
}

extension XCTestCase {
    /// 量**畫出來的像素**：一次啟動只截一張全螢幕圖，先確認左緣畫布真的是指定的外觀（沒切過去會量到
    /// 淺色還照樣綠），再逐一裁各元素的範圍（內縮 4pt，不把外框當字）量對比，要 ≥4.5:1。
    @MainActor
    func assertReadable(
        _ elements: [XCUIElement], dark: Bool, screen: TapTargetGateScreenName, in app: XCUIApplication,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let name = "\(screen.rawValue)（\(dark ? "深" : "淺")）"
        for element in elements {
            XCTAssertTrue(
                element.waitForExistence(timeout: UITestTimeouts.standard), "\(name)找不到 \(element)",
                file: file, line: line
            )
        }
        let shot = app.screenshot().image
        let attachment = XCTAttachment(image: shot)
        attachment.name = name
        add(attachment)

        let strip = CGRect(x: 2, y: shot.size.height * 0.3, width: 6, height: shot.size.height * 0.3)
        let canvas = ElementPixels(shot, in: strip)?.background ?? -1
        XCTAssertTrue(
            dark ? (0..<0.05).contains(canvas) : canvas > 0.8,
            "\(name)畫布亮度 \(canvas) 不是這個外觀——以下對比量的不是這一版", file: file, line: line
        )
        let screenBounds = CGRect(origin: .zero, size: shot.size)
        for element in elements {
            let frame = element.frame
            XCTAssertTrue(screenBounds.contains(frame), "\(name)「\(element.label)」不在畫面內", file: file, line: line)
            let ratio = ElementPixels(shot, in: frame.insetBy(dx: 4, dy: 4))?.bestContrast ?? 0
            XCTAssertGreaterThanOrEqual(
                ratio, 4.5, "\(name)「\(element.label)」對比 \(String(format: "%.2f", ratio)):1",
                file: file, line: line
            )
        }
    }
}
