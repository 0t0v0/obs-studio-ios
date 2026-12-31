import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import Metal
import SwiftUI
import UIKit

/// GPU-accelerated CoreImage/Metal multi-source scene compositor with OBS transitions.
final class VideoCompositor {
    private let ciContext: CIContext
    private var pixelBufferPool: CVPixelBufferPool?
    private var poolSize: CGSize = .zero

    private var textCache: [String: CIImage] = [:]
    private var imageCache: [String: CIImage] = [:]
    private let cacheLock = NSLock()

    init() {
        if let device = MTLCreateSystemDefaultDevice() {
            self.ciContext = CIContext(mtlDevice: device, options: [
                .workingColorSpace: CGColorSpaceCreateDeviceRGB(),
                .cacheIntermediates: false
            ])
        } else {
            self.ciContext = CIContext(options: [.useSoftwareRenderer: false])
        }
    }

    func invalidateImageCache(fileName: String? = nil) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let name = fileName {
            imageCache.removeValue(forKey: name)
        } else {
            imageCache.removeAll()
        }
    }

    /// Renders a single scene into a CIImage of `canvasSize`.
    func composeCIImage(
        scene: OBSScene,
        canvasSize: CGSize,
        cameraBuffer: CVPixelBuffer?,
        screenBuffer: CVPixelBuffer?
    ) -> CIImage {
        let canvasRect = CGRect(origin: .zero, size: canvasSize)
        var composite = CIImage(color: CIColor(red: 0.05, green: 0.055, blue: 0.075, alpha: 1.0))
            .cropped(to: canvasRect)

        // OBS renders bottom source first, top source last
        for source in scene.sources.reversed() {
            guard source.isVisible, source.kind.isVisual else { continue }
            guard let layer = renderSource(
                source,
                canvasSize: canvasSize,
                cameraBuffer: cameraBuffer,
                screenBuffer: screenBuffer
            ) else { continue }

            composite = layer.composited(over: composite).cropped(to: canvasRect)
        }
        return composite
    }

    /// Blends two scenes using the selected OBS transition (Cut, Fade, Slide, Swipe).
    func composeWithTransition(
        from fromScene: OBSScene?,
        to toScene: OBSScene,
        transition: OBSTransitionKind,
        progress: Double,
        canvasSize: CGSize,
        cameraBuffer: CVPixelBuffer?,
        screenBuffer: CVPixelBuffer?
    ) -> CIImage {
        let toImage = composeCIImage(
            scene: toScene,
            canvasSize: canvasSize,
            cameraBuffer: cameraBuffer,
            screenBuffer: screenBuffer
        )

        guard let fromScene = fromScene, progress > 0.001, progress < 0.999, transition != .cut else {
            return toImage
        }

        let fromImage = composeCIImage(
            scene: fromScene,
            canvasSize: canvasSize,
            cameraBuffer: cameraBuffer,
            screenBuffer: screenBuffer
        )
        let canvasRect = CGRect(origin: .zero, size: canvasSize)
        let p = CGFloat(max(0, min(1, progress)))

        switch transition {
        case .cut:
            return toImage

        case .fade:
            let fadedTo = toImage.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: p)
            ])
            return fadedTo.composited(over: fromImage).cropped(to: canvasRect)

        case .slide:
            let dx = canvasSize.width * (1.0 - p)
            let shiftedTo = toImage.transformed(by: CGAffineTransform(translationX: dx, y: 0))
            let shiftedFrom = fromImage.transformed(by: CGAffineTransform(translationX: -canvasSize.width * p, y: 0))
            return shiftedTo.composited(over: shiftedFrom).cropped(to: canvasRect)

        case .swipe:
            let revealWidth = canvasSize.width * p
            let croppedTo = toImage.cropped(to: CGRect(x: 0, y: 0, width: revealWidth, height: canvasSize.height))
            return croppedTo.composited(over: fromImage).cropped(to: canvasRect)
        }
    }

    func renderPixelBuffer(from image: CIImage, size: CGSize) -> CVPixelBuffer? {
        ensurePool(for: size)
        guard let pool = pixelBufferPool else { return nil }
        var pixelBufferOut: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBufferOut)
        guard status == kCVReturnSuccess, let buffer = pixelBufferOut else { return nil }

        ciContext.render(
            image,
            to: buffer,
            bounds: CGRect(origin: .zero, size: size),
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        return buffer
    }

    func renderCGImage(from image: CIImage, size: CGSize) -> CGImage? {
        ciContext.createCGImage(image, from: CGRect(origin: .zero, size: size))
    }

    // MARK: - Source Layer Rendering

    private func renderSource(
        _ source: OBSSource,
        canvasSize: CGSize,
        cameraBuffer: CVPixelBuffer?,
        screenBuffer: CVPixelBuffer?
    ) -> CIImage? {
        let targetW = max(16, CGFloat(source.transform.width) * canvasSize.width)
        let targetH = max(16, CGFloat(source.transform.height) * canvasSize.height)
        // CoreImage has bottom-left origin; OBS normalized transform uses top-left origin
        let targetX = CGFloat(source.transform.x) * canvasSize.width
        let targetY = canvasSize.height - (CGFloat(source.transform.y) * canvasSize.height) - targetH
        let targetRect = CGRect(x: targetX, y: targetY, width: targetW, height: targetH)

        var rawImage: CIImage?

        switch source.kind {
        case .camera:
            if let cam = cameraBuffer {
                var ci = CIImage(cvPixelBuffer: cam)
                if source.mirrorCamera {
                    ci = ci.oriented(.upMirrored)
                }
                rawImage = aspectFill(ci, into: targetRect)
            } else {
                rawImage = cachedPlaceholderImage(
                    key: "cam_placeholder_\(Int(targetW))x\(Int(targetH))",
                    title: "VIDEO CAPTURE DEVICE",
                    subtitle: "Waiting for iPhone Camera...",
                    size: targetRect.size,
                    accent: UIColor.obsHex("#16B1F3")
                ).transformed(by: CGAffineTransform(translationX: targetRect.minX, y: targetRect.minY))
            }

        case .screenCapture:
            if let screen = screenBuffer {
                let ci = CIImage(cvPixelBuffer: screen)
                rawImage = aspectFit(ci, into: targetRect)
            } else {
                rawImage = cachedPlaceholderImage(
                    key: "screen_placeholder_\(Int(targetW))x\(Int(targetH))",
                    title: "DISPLAY CAPTURE (REPLAYKIT)",
                    subtitle: "Tap 'Start Screen Capture' in Controls or Source Properties",
                    size: targetRect.size,
                    accent: UIColor.obsHex("#805FD3")
                ).transformed(by: CGAffineTransform(translationX: targetRect.minX, y: targetRect.minY))
            }

        case .colorSource:
            let uiColor = UIColor.obsHex(source.fillColorHex)
            rawImage = CIImage(color: CIColor(color: uiColor)).cropped(to: targetRect)

        case .image:
            if let fileName = source.imageFileName, let loaded = loadCachedImage(fileName: fileName) {
                rawImage = aspectFit(loaded, into: targetRect)
            } else {
                rawImage = cachedPlaceholderImage(
                    key: "img_placeholder_\(Int(targetW))x\(Int(targetH))",
                    title: "IMAGE SOURCE",
                    subtitle: "Open Source Properties to select an image",
                    size: targetRect.size,
                    accent: UIColor.obsHex("#37D247")
                ).transformed(by: CGAffineTransform(translationX: targetRect.minX, y: targetRect.minY))
            }

        case .text:
            let textCI = cachedTextImage(source: source, size: targetRect.size)
            rawImage = textCI.transformed(by: CGAffineTransform(translationX: targetRect.minX, y: targetRect.minY))

        case .audioInput:
            return nil
        }

        guard var image = rawImage else { return nil }

        // Apply rotation around targetRect center if needed
        if abs(source.transform.rotationDegrees) > 0.1 {
            let radians = CGFloat(-source.transform.rotationDegrees) * .pi / 180.0
            let cx = targetRect.midX
            let cy = targetRect.midY
            let t = CGAffineTransform(translationX: cx, y: cy)
                .rotated(by: radians)
                .translatedBy(x: -cx, y: -cy)
            image = image.transformed(by: t)
        }

        // Apply opacity
        let alpha = CGFloat(max(0.0, min(1.0, source.transform.opacity)))
        if alpha < 0.999 {
            image = image.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)
            ])
        }

        return image
    }

    private func aspectFill(_ image: CIImage, into rect: CGRect) -> CIImage {
        let ext = image.extent
        guard ext.width > 0, ext.height > 0 else { return image }
        let scale = max(rect.width / ext.width, rect.height / ext.height)
        let scaledW = ext.width * scale
        let scaledH = ext.height * scale
        let dx = rect.minX + (rect.width - scaledW) * 0.5 - ext.minX * scale
        let dy = rect.minY + (rect.height - scaledH) * 0.5 - ext.minY * scale
        return image
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: dx, y: dy))
            .cropped(to: rect)
    }

    private func aspectFit(_ image: CIImage, into rect: CGRect) -> CIImage {
        let ext = image.extent
        guard ext.width > 0, ext.height > 0 else { return image }
        let scale = min(rect.width / ext.width, rect.height / ext.height)
        let scaledW = ext.width * scale
        let scaledH = ext.height * scale
        let dx = rect.minX + (rect.width - scaledW) * 0.5 - ext.minX * scale
        let dy = rect.minY + (rect.height - scaledH) * 0.5 - ext.minY * scale
        return image
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: dx, y: dy))
    }

    private func loadCachedImage(fileName: String) -> CIImage? {
        cacheLock.lock()
        if let existing = imageCache[fileName] {
            cacheLock.unlock()
            return existing
        }
        cacheLock.unlock()

        let url = Self.imagesDirectory().appendingPathComponent(fileName)
        guard let uiImage = UIImage(contentsOfFile: url.path),
              let ci = CIImage(image: uiImage) else {
            return nil
        }

        cacheLock.lock()
        imageCache[fileName] = ci
        cacheLock.unlock()
        return ci
    }

    private func cachedTextImage(source: OBSSource, size: CGSize) -> CIImage {
        let w = max(32, Int(size.width))
        let h = max(24, Int(size.height))
        let key = "\(source.textContent)|\(Int(source.fontSize))|\(source.textColorHex)|\(source.textBackgroundHex)|\(Int(source.textBackgroundOpacity * 100))|\(w)x\(h)"

        cacheLock.lock()
        if let cached = textCache[key] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h))
        let uiImage = renderer.image { ctx in
            let bounds = CGRect(x: 0, y: 0, width: w, height: h)
            if source.textBackgroundOpacity > 0.01 {
                let bgColor = UIColor.obsHex(source.textBackgroundHex)
                    .withAlphaComponent(CGFloat(source.textBackgroundOpacity))
                let path = UIBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), cornerRadius: 10)
                bgColor.setFill()
                path.fill()
            }

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byWordWrapping

            let scaledFontSize = max(14, min(CGFloat(source.fontSize), CGFloat(h) * 0.62))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: scaledFontSize, weight: .bold),
                .foregroundColor: UIColor.obsHex(source.textColorHex),
                .paragraphStyle: paragraph
            ]
            let textStr = source.textContent as NSString
            let textBounds = textStr.boundingRect(
                with: CGSize(width: CGFloat(w) - 20, height: CGFloat(h) - 10),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs,
                context: nil
            )
            let drawRect = CGRect(
                x: 10,
                y: max(4, (CGFloat(h) - textBounds.height) * 0.5),
                width: CGFloat(w) - 20,
                height: textBounds.height + 4
            )
            textStr.draw(in: drawRect, withAttributes: attrs)
        }

        let ci = CIImage(image: uiImage) ?? CIImage(color: .clear).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
        cacheLock.lock()
        if textCache.count > 32 { textCache.removeAll() }
        textCache[key] = ci
        cacheLock.unlock()
        return ci
    }

    private func cachedPlaceholderImage(
        key: String,
        title: String,
        subtitle: String,
        size: CGSize,
        accent: UIColor
    ) -> CIImage {
        let w = max(64, Int(size.width))
        let h = max(48, Int(size.height))
        cacheLock.lock()
        if let cached = textCache[key] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h))
        let uiImage = renderer.image { ctx in
            let rect = CGRect(x: 0, y: 0, width: w, height: h)
            UIColor(red: 0.11, green: 0.12, blue: 0.15, alpha: 1.0).setFill()
            ctx.fill(rect)

            accent.withAlphaComponent(0.35).setStroke()
            let border = UIBezierPath(rect: rect.insetBy(dx: 3, dy: 3))
            border.lineWidth = 3
            border.stroke()

            let pStyle = NSMutableParagraphStyle()
            pStyle.alignment = .center

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: max(16, CGFloat(h) * 0.06), weight: .bold),
                .foregroundColor: UIColor.white,
                .paragraphStyle: pStyle
            ]
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: max(12, CGFloat(h) * 0.036), weight: .medium),
                .foregroundColor: UIColor(white: 0.72, alpha: 1.0),
                .paragraphStyle: pStyle
            ]

            (title as NSString).draw(
                in: CGRect(x: 20, y: CGFloat(h) * 0.40, width: CGFloat(w) - 40, height: 44),
                withAttributes: titleAttrs
            )
            (subtitle as NSString).draw(
                in: CGRect(x: 20, y: CGFloat(h) * 0.52, width: CGFloat(w) - 40, height: 44),
                withAttributes: subAttrs
            )
        }

        let ci = CIImage(image: uiImage) ?? CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
        cacheLock.lock()
        if textCache.count > 32 { textCache.removeAll() }
        textCache[key] = ci
        cacheLock.unlock()
        return ci
    }

    private func ensurePool(for size: CGSize) {
        if pixelBufferPool != nil && poolSize == size { return }
        poolSize = size
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attrs as CFDictionary, &pixelBufferPool)
    }

    static func imagesDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("OBSImages", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
}

extension UIColor {
    static func obsHex(_ hexString: String) -> UIColor {
        var cleaned = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        var value: UInt64 = 0x284CB8
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}
