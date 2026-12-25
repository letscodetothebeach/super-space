//
//  SpaceDockIconSet.swift
//  Rapto
//
//  An app's icon drawn once into bitmaps, so a frame of the hover magnification only composites
//  them. Resampling the app's own multi-resolution icon at a new size on every frame is what made the
//  dock stutter, and rounding each size to whole pixels made the neighbours shiver.
//

import AppKit
import SwiftUI

/// Which bitmaps to draw for an icon at a scale. Pure, so it can be tested.
nonisolated enum SpaceDockIconLevels {
    /// The magnification the biggest bitmap is made for. The settings allow up to this, so a change of
    /// the setting never needs the icons drawn again.
    static let maxScale: CGFloat = 3
    /// Sizes of the bitmaps as multiples of the icon's size at rest, like the levels of a mipmap: a
    /// bitmap is never scaled down by much more than this ratio, so no level aliases or shimmers.
    static let levels: [CGFloat] = [1, 1.5, 2.25, 3]
    /// A bigger level fades in over the smaller one across this part of the smaller one's scale.
    static let crossover: CGFloat = 0.12

    /// The bitmaps to draw for an icon at `scale`, from the ones for a rest size of `restPixels`: the
    /// first is the base, the second, when there is one, fades in over it by `opacity`.
    static func layers(restPixels: Int, scale: CGFloat) -> (base: Int, over: Int?, opacity: Double) {
        let sizes = levels.map { max(1, Int((CGFloat(restPixels) * $0).rounded())) }
        var index = 0
        for candidate in levels.indices where levels[candidate] <= scale { index = candidate }
        guard index + 1 < levels.count else { return (sizes[index], nil, 1) }
        let t = (scale / levels[index] - 1) / crossover
        guard t > 0 else { return (sizes[index], nil, 1) }
        guard t < 1 else { return (sizes[index + 1], nil, 1) }
        return (sizes[index], sizes[index + 1], Double(t))
    }
}

@MainActor
final class SpaceDockIconSet {
    /// The sets live as long as the icon they were made from: a changed icon is a new image.
    private static let store = NSMapTable<NSImage, SpaceDockIconSet>.weakToStrongObjects()

    static func set(for image: NSImage) -> SpaceDockIconSet {
        if let existing = store.object(forKey: image) { return existing }
        let created = SpaceDockIconSet(image)
        store.setObject(created, forKey: image)
        return created
    }

    private var bitmaps: [Int: CGImage] = [:]
    private weak var source: NSImage?

    private init(_ image: NSImage) {
        source = image
    }

    /// The icon drawn into a square of `pixels`, once.
    func bitmap(pixels: Int) -> CGImage? {
        if let cached = bitmaps[pixels] { return cached }
        guard let source, let image = Self.render(source, pixels: pixels) else { return nil }
        bitmaps[pixels] = image
        return image
    }

    static func render(_ image: NSImage, pixels: Int) -> CGImage? {
        guard pixels > 0, image.size.width > 0, image.size.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.interpolationQuality = .high
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        graphics.imageInterpolation = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        image.draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}

/// One app icon in the dock. At rest it is the bitmap made for exactly this size. While it grows, bigger
/// bitmaps take over and a transform does the scaling; the layout size never changes.
struct SpaceDockIconImage: View {
    let icon: NSImage
    let size: CGFloat
    /// How far the icon is magnified: 1 at rest.
    let scale: CGFloat
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let set = SpaceDockIconSet.set(for: icon)
        let restPixels = max(1, Int((size * displayScale).rounded()))
        let layers = SpaceDockIconLevels.layers(restPixels: restPixels, scale: scale)
        if let base = set.bitmap(pixels: layers.base) {
            ZStack {
                image(base)
                if let overPixels = layers.over, let over = set.bitmap(pixels: overPixels) {
                    image(over).opacity(layers.opacity)
                }
            }
            .frame(width: size, height: size)
        } else {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        }
    }

    private func image(_ cgImage: CGImage) -> some View {
        Image(decorative: cgImage, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}
