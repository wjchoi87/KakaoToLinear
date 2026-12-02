// KakaoToLinear 앱 아이콘 생성기.
// 사용법: swift scripts/make-icon.swift Resources/AppIcon.icns
// iconset 크기마다 벡터로 다시 그려 PNG를 만들고 iconutil로 icns를 묶는다. 1024 미리보기 PNG도 남긴다.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
  FileHandle.standardError.write(Data("사용법: swift scripts/make-icon.swift <출력.icns>\n".utf8))
  exit(64)
}
let output = URL(fileURLWithPath: arguments[1])

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
  NSColor(
    srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
    green: CGFloat((hex >> 8) & 0xFF) / 255,
    blue: CGFloat(hex & 0xFF) / 255,
    alpha: alpha)
}

func drawMaster(size: Int) -> NSBitmapImageRep {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  let scale = CGFloat(size) / 1024
  let transform = NSAffineTransform()
  transform.scale(by: scale)
  transform.concat()

  // macOS 아이콘 그리드: 1024 캔버스 안 824 본체, 코너 반경 185.
  let body = NSRect(x: 100, y: 100, width: 824, height: 824)
  let bodyPath = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

  NSGraphicsContext.saveGraphicsState()
  let shadow = NSShadow()
  shadow.shadowColor = color(0x000000, 0.28)
  // NSShadow는 CTM 스케일을 받지 않으므로 직접 곱한다.
  shadow.shadowOffset = NSSize(width: 0, height: -12 * scale)
  shadow.shadowBlurRadius = 28 * scale
  shadow.set()
  color(0x5E6AD2).setFill()
  bodyPath.fill()
  NSGraphicsContext.restoreGraphicsState()

  // 배경: Linear 인디고 세로 그라디언트.
  NSGradient(starting: color(0x7480E8), ending: color(0x4148B0))!
    .draw(in: bodyPath, angle: -90)

  // 카카오 옐로 말풍선 (꼬리는 왼쪽 아래).
  let bubbleRect = NSRect(x: 214, y: 330, width: 596, height: 440)
  let bubble = NSBezierPath(roundedRect: bubbleRect, xRadius: 150, yRadius: 150)
  let tail = NSBezierPath()
  tail.move(to: NSPoint(x: 300, y: 380))
  tail.line(to: NSPoint(x: 250, y: 236))
  tail.line(to: NSPoint(x: 420, y: 340))
  tail.close()
  bubble.append(tail)
  NSGraphicsContext.saveGraphicsState()
  let bubbleShadow = NSShadow()
  bubbleShadow.shadowColor = color(0x1B1F5E, 0.35)
  bubbleShadow.shadowOffset = NSSize(width: 0, height: -10 * scale)
  bubbleShadow.shadowBlurRadius = 24 * scale
  bubbleShadow.set()
  color(0xFEE500).setFill()
  bubble.fill()
  NSGraphicsContext.restoreGraphicsState()

  // 말풍선 안의 화살표: 카톡 대화 → Linear 이슈.
  let arrow = NSBezierPath()
  arrow.lineWidth = 64
  arrow.lineCapStyle = .round
  arrow.lineJoinStyle = .round
  arrow.move(to: NSPoint(x: 360, y: 550))
  arrow.line(to: NSPoint(x: 650, y: 550))
  arrow.move(to: NSPoint(x: 548, y: 650))
  arrow.line(to: NSPoint(x: 650, y: 550))
  arrow.line(to: NSPoint(x: 548, y: 450))
  color(0x3B42A6).setStroke()
  arrow.stroke()

  NSGraphicsContext.restoreGraphicsState()
  return rep
}

let fm = FileManager.default
let work = fm.temporaryDirectory.appending(path: "kakaotolinear-icon-\(UUID().uuidString)")
let iconset = work.appending(path: "AppIcon.iconset")
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: work) }

// 크기마다 벡터에서 다시 그려 작은 크기도 선명하게 만든다.
let entries: [(String, Int)] = [
  ("icon_16x16", 16), ("icon_16x16@2x", 32),
  ("icon_32x32", 32), ("icon_32x32@2x", 64),
  ("icon_128x128", 128), ("icon_128x128@2x", 256),
  ("icon_256x256", 256), ("icon_256x256@2x", 512),
  ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in entries {
  guard let png = drawMaster(size: px).representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("PNG 인코딩 실패: \(name)\n".utf8))
    exit(1)
  }
  try png.write(to: iconset.appending(path: "\(name).png"))
}

// 미리보기용 1024 PNG도 출력 옆에 남긴다.
let preview = output.deletingPathExtension().appendingPathExtension("png")
try drawMaster(size: 1024).representation(using: .png, properties: [:])!.write(to: preview)

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
  FileHandle.standardError.write(Data("iconutil 실패\n".utf8))
  exit(1)
}
print(output.path)
