#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

SRC_SVG="${2:-$REPO_ROOT/Sources/KeymoteApp/Resources/Icons/keymote-app-icon.svg}"
OUT_ICNS="${1:-$REPO_ROOT/dist/AppIcon.icns}"

if [[ ! -f "$SRC_SVG" ]]; then
    echo "Error: source SVG not found: $SRC_SVG" >&2
    exit 1
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/keymote-icon.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

# 1. Rasterize canonical 512x512 SVG at 1024x1024 RGBA via built-in macOS QuickLook
qlmanage -t -s 1024 -o "$TMP_DIR" "$SRC_SVG" >/dev/null 2>&1
RAW_PNG="$TMP_DIR/$(basename "$SRC_SVG").png"
if [[ ! -f "$RAW_PNG" ]]; then
    echo "Error: qlmanage failed to render $SRC_SVG" >&2
    exit 1
fi

ICONSET_DIR="$TMP_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

# 2. Composite onto Apple macOS HIG 1024x1024 App Icon grid (824x824 squircle + native drop shadow)
#    and emit all 10 standard .iconset PNG resolutions via headless CoreGraphics + ImageIO.
swift - "$RAW_PNG" "$ICONSET_DIR" <<'SWIFT'
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let rawPath = CommandLine.arguments[1]
let iconsetDir = CommandLine.arguments[2]

guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: rawPath) as CFURL, nil),
      let rawImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    fputs("Error: failed to load rasterized SVG PNG\n", stderr)
    exit(1)
}

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

func makeContext(size: Int) -> CGContext {
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        fputs("Error: failed to create CGContext(\(size))\n", stderr)
        exit(1)
    }
    ctx.interpolationQuality = .high
    return ctx
}

// Master 1024x1024 HIG canvas:
// 1) qlmanage renders SVGs onto an opaque white background, so first clip the rasterized
//    image to the exact continuous squircle contour (in 512x512 SVG coords -> 1024x1024)
//    so every pixel outside the squircle is strictly transparent (alpha = 0).
// 2) Scale the [24..488] (464px) squircle cleanly onto Apple's HIG [100..924] (824x824)
//    grid and cast a soft macOS drop shadow along the curved squircle contour.
let masterSize = 1024
let scaleToRaw = Double(rawImage.width) / 512.0

func makeSquirclePath(scale s: Double, offsetX ox: Double = 0, offsetY oy: Double = 0) -> CGPath {
    // Note: squircle is vertically symmetric around y = 256, so SVG y-down == CG y-up.
    func p(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: ox + x * s, y: oy + y * s)
    }
    let path = CGMutablePath()
    path.move(to: p(179, 24))
    path.addLine(to: p(333, 24))
    path.addCurve(to: p(461, 51), control1: p(398, 24), control2: p(434, 24))
    path.addCurve(to: p(488, 179), control1: p(488, 78), control2: p(488, 114))
    path.addLine(to: p(488, 333))
    path.addCurve(to: p(461, 461), control1: p(488, 398), control2: p(488, 434))
    path.addCurve(to: p(333, 488), control1: p(434, 488), control2: p(398, 488))
    path.addLine(to: p(179, 488))
    path.addCurve(to: p(51, 461), control1: p(114, 488), control2: p(78, 488))
    path.addCurve(to: p(24, 333), control1: p(24, 434), control2: p(24, 398))
    path.addLine(to: p(24, 179))
    path.addCurve(to: p(51, 51), control1: p(24, 114), control2: p(24, 78))
    path.addCurve(to: p(179, 24), control1: p(78, 24), control2: p(114, 24))
    path.closeSubpath()
    return path
}

let clippedCtx = makeContext(size: rawImage.width)
clippedCtx.addPath(makeSquirclePath(scale: scaleToRaw))
clippedCtx.clip()
clippedCtx.draw(rawImage, in: CGRect(x: 0, y: 0, width: rawImage.width, height: rawImage.height))

guard let clippedSquircle = clippedCtx.makeImage() else {
    fputs("Error: failed to clip rasterized SVG to squircle alpha mask\n", stderr)
    exit(1)
}

let masterCtx = makeContext(size: masterSize)
let drawSide = 824.0 / (464.0 / 512.0)
let drawOrigin = (Double(masterSize) - drawSide) / 2.0
let drawRect = CGRect(x: drawOrigin, y: drawOrigin, width: drawSide, height: drawSide)

masterCtx.saveGState()
masterCtx.setShadow(
    offset: CGSize(width: 0, height: -12),
    blur: 22,
    color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.32])
)
masterCtx.draw(clippedSquircle, in: drawRect)
masterCtx.restoreGState()

guard let masterImage = masterCtx.makeImage() else {
    fputs("Error: failed to finalize master 1024x1024 icon\n", stderr)
    exit(1)
}

let outputs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in outputs {
    let imageToWrite: CGImage
    if px == masterSize {
        imageToWrite = masterImage
    } else {
        let ctx = makeContext(size: px)
        ctx.draw(masterImage, in: CGRect(x: 0, y: 0, width: px, height: px))
        guard let resized = ctx.makeImage() else {
            fputs("Error: failed to resize icon to \(px)px\n", stderr)
            exit(1)
        }
        imageToWrite = resized
    }

    let outURL = URL(fileURLWithPath: iconsetDir).appendingPathComponent(filename)
    guard let dest = CGImageDestinationCreateWithURL(
        outURL as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        fputs("Error: failed to create PNG destination for \(filename)\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(dest, imageToWrite, nil)
    guard CGImageDestinationFinalize(dest) else {
        fputs("Error: failed to write \(filename)\n", stderr)
        exit(1)
    }
}
SWIFT

mkdir -p "$(dirname "$OUT_ICNS")"
iconutil -c icns "$ICONSET_DIR" -o "$OUT_ICNS"
echo "Generated: $OUT_ICNS"
