#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

/// Converts a square source icon image (with white outer studio margin) into a
/// transparent 1024x1024 Apple-HIG compliant macOS squircle PNG with soft shadow.

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: pack_icon.swift <input_image> <output_png>\n", stderr)
    exit(1)
}

let inputPath = CommandLine.arguments[1]
let outputPath = CommandLine.arguments[2]

guard let nsImage = NSImage(contentsOfFile: inputPath),
      let srcCG = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load image at \(inputPath)\n", stderr)
    exit(1)
}

let w = srcCG.width
let h = srcCG.height

// Read pixels to auto-detect the exact squircle rim bounding box (non-pure-white pixels)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
var pixels = [UInt8](repeating: 0, count: w * h * 4)
guard let probeCtx = CGContext(
    data: &pixels,
    width: w,
    height: h,
    bitsPerComponent: 8,
    bytesPerRow: w * 4,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    exit(1)
}
probeCtx.draw(srcCG, in: CGRect(x: 0, y: 0, width: w, height: h))

// Find the outer squircle bezel edge along the horizontal and vertical midlines.
// Pure white studio backdrop is >= 252; the light silver squircle rim drops below 244.
func isBorderPixel(x: Int, y: Int) -> Bool {
    let idx = (y * w + x) * 4
    let r = Int(pixels[idx])
    let g = Int(pixels[idx + 1])
    let b = Int(pixels[idx + 2])
    return (r + g + b) / 3 < 244
}

let midY = h / 2
let midX = w / 2
var leftEdge = 0
for x in 0..<midX {
    if isBorderPixel(x: x, y: midY) { leftEdge = x; break }
}
var rightEdge = w - 1
for x in stride(from: w - 1, through: midX, by: -1) {
    if isBorderPixel(x: x, y: midY) { rightEdge = x; break }
}
var topEdge = 0
for y in 0..<midY {
    if isBorderPixel(x: midX, y: y) { topEdge = y; break }
}
var bottomEdge = h - 1
for y in stride(from: h - 1, through: midY, by: -1) {
    if isBorderPixel(x: midX, y: y) { bottomEdge = y; break }
}

// Inset slightly (6px) to trim any outer studio shadow fringe cleanly
let trim = 6
let cropX = max(0, leftEdge + trim)
let cropY = max(0, topEdge + trim)
let cropW = max(1, rightEdge - leftEdge - trim * 2)
let cropH = max(1, bottomEdge - topEdge - trim * 2)
let side = min(cropW, cropH)
let cropRect = CGRect(
    x: cropX + (cropW - side) / 2,
    y: cropY + (cropH - side) / 2,
    width: side,
    height: side
)

print("Detected squircle crop rect: \(cropRect) in \(w)x\(h)")

guard let cropped = srcCG.cropping(to: cropRect) else {
    fputs("Failed to crop source image\n", stderr)
    exit(1)
}

// Compose into transparent 1024x1024 Apple HIG icon canvas (824x824 squircle + soft shadow)
let outSize: CGFloat = 1024
guard let outCtx = CGContext(
    data: nil,
    width: Int(outSize),
    height: Int(outSize),
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    exit(1)
}

outCtx.setAllowsAntialiasing(true)
outCtx.setShouldAntialias(true)
outCtx.interpolationQuality = .high

let inset: CGFloat = 100
let iconRect = CGRect(x: inset, y: inset, width: outSize - inset * 2, height: outSize - inset * 2)
let cornerRadius: CGFloat = 186
let squirclePath = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius).cgPath

// 1. Soft macOS icon drop shadow
outCtx.saveGState()
outCtx.setShadow(
    offset: CGSize(width: 0, height: -16),
    blur: 32,
    color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.24)
)
outCtx.addPath(squirclePath)
outCtx.setFillColor(CGColor(srgbRed: 0.96, green: 0.97, blue: 0.98, alpha: 1.0))
outCtx.fillPath()
outCtx.restoreGState()

// 2. Clipped icon artwork
outCtx.saveGState()
outCtx.addPath(squirclePath)
outCtx.clip()
outCtx.draw(cropped, in: iconRect)

// Crisp subtle silver hairline border so it defines cleanly against both light & dark wallpapers
let rimRect = iconRect.insetBy(dx: 2.5, dy: 2.5)
let rimPath = NSBezierPath(roundedRect: rimRect, xRadius: cornerRadius - 2.5, yRadius: cornerRadius - 2.5).cgPath
outCtx.addPath(rimPath)
outCtx.setLineWidth(5)
outCtx.setStrokeColor(CGColor(srgbRed: 0.55, green: 0.58, blue: 0.64, alpha: 0.26))
outCtx.strokePath()
outCtx.restoreGState()

guard let finalCG = outCtx.makeImage() else {
    exit(1)
}
let rep = NSBitmapImageRep(cgImage: finalCG)
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    exit(1)
}
try pngData.write(to: URL(fileURLWithPath: outputPath))
print("Saved transparent Apple-HIG icon PNG to \(outputPath)")
