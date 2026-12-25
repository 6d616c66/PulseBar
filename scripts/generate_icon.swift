#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: generate_icon.swift <source-image> <output-iconset-dir>\n", stderr)
    exit(1)
}

let sourcePath = CommandLine.arguments[1]
let iconsetPath = CommandLine.arguments[2]

guard let sourceImage = NSImage(contentsOfFile: sourcePath),
      let sourceCG = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Error: Failed to load source image at \(sourcePath)\n", stderr)
    exit(1)
}

func makeMasterIconImage(from cgImage: CGImage) -> CGImage {
    let canvasSize = 1024
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

    guard let ctx = CGContext(
        data: nil,
        width: canvasSize,
        height: canvasSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        fatalError("Failed to create CGContext")
    }

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS HIG App Icon proportions: 824x824 rounded squircle centered inside 1024x1024 canvas
    let iconSize: CGFloat = 824
    let inset: CGFloat = (CGFloat(canvasSize) - iconSize) / 2.0
    let iconRect = CGRect(x: inset, y: inset, width: iconSize, height: iconSize)
    let cornerRadius: CGFloat = iconSize * 0.225 // ~185.4pt continuous feel

    let squirclePath = CGPath(
        roundedRect: iconRect,
        cornerWidth: cornerRadius,
        cornerHeight: cornerRadius,
        transform: nil
    )

    // 1. Subtle authentic macOS ambient drop shadow behind the squircle
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -14),
        blur: 28,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.42)
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(CGColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Draw clipped artwork inside the squircle (slightly zoomed 1.04x to eliminate any edge artifacts)
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let bleed: CGFloat = 18
    let drawRect = iconRect.insetBy(dx: -bleed, dy: -bleed)
    ctx.draw(cgImage, in: drawRect)

    // 3. Subtle top specular glass sheen
    let sheenColors = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.14),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.02),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    if let sheenGradient = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 0.32, 0.55]) {
        ctx.drawLinearGradient(
            sheenGradient,
            start: CGPoint(x: iconRect.midX, y: iconRect.maxY),
            end: CGPoint(x: iconRect.midX, y: iconRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // 4. Crisp inner specular rim bevel
    ctx.saveGState()
    let borderRect = iconRect.insetBy(dx: 1.5, dy: 1.5)
    let borderPath = CGPath(
        roundedRect: borderRect,
        cornerWidth: cornerRadius - 1.5,
        cornerHeight: cornerRadius - 1.5,
        transform: nil
    )
    ctx.addPath(borderPath)
    ctx.replacePathWithStrokedPath()
    ctx.clip()

    let rimColors = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.28),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.06)
    ] as CFArray
    if let rimGradient = CGGradient(colorsSpace: colorSpace, colors: rimColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            rimGradient,
            start: CGPoint(x: iconRect.midX, y: iconRect.maxY),
            end: CGPoint(x: iconRect.midX, y: iconRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    guard let result = ctx.makeImage() else {
        fatalError("Failed to create master icon image")
    }
    return result
}

func writeResizedPNG(_ image: CGImage, size: Int, to url: URL) throws {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "IconGen", code: 1)
    }

    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))

    guard let resized = ctx.makeImage() else {
        throw NSError(domain: "IconGen", code: 2)
    }

    let rep = NSBitmapImageRep(cgImage: resized)
    rep.size = NSSize(width: size, height: size)
    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 3)
    }
    try pngData.write(to: url)
}

let fm = FileManager.default
let iconsetURL = URL(fileURLWithPath: iconsetPath)
try? fm.removeItem(at: iconsetURL)
try fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let master = makeMasterIconImage(from: sourceCG)

// Also save a crisp 512px preview PNG next to Resources for quick viewing
let previewURL = iconsetURL.deletingLastPathComponent().appendingPathComponent("AppIconPreview.png")
try writeResizedPNG(master, size: 512, to: previewURL)

let specs: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for spec in specs {
    try writeResizedPNG(master, size: spec.px, to: iconsetURL.appendingPathComponent(spec.name))
}

print("Generated iconset at \(iconsetPath)")
