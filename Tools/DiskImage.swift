// Dresses the disk image that Stint is handed out in. Used by make-dmg.sh.
//
//   DiskImage background <file.tiff>    draws the picture behind the icons, for normal and Retina screens
//   DiskImage window <mounted volume>   writes how Finder shows the volume: size, icon places, background and volume icon
//
// The window is written straight into .DS_Store, so nothing has to click around in Finder, and every build looks the same.

import AppKit
import Darwin

enum Layout {
    static let window = CGSize(width: 660, height: 420)
    static let titleBar: CGFloat = 32
    static let icon: CGFloat = 128
    static let textSize: CGFloat = 13
    /// The icons sit on the ring, at nine and three o'clock.
    static let center = CGPoint(x: 330, y: 214)
    static let radius: CGFloat = 158
    static let app = CGPoint(x: center.x - radius, y: center.y)
    static let folder = CGPoint(x: center.x + radius, y: center.y)
}

struct Problem: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

// MARK: - The picture

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

/// A point on the ring. Degrees run clockwise from nine o'clock, so 90 is the top.
func onRing(_ degrees: CGFloat, _ radius: CGFloat = Layout.radius) -> CGPoint {
    let angle = (180 + degrees) * .pi / 180
    return CGPoint(x: Layout.center.x + cos(angle) * radius, y: Layout.center.y + sin(angle) * radius)
}

func arc(from start: CGFloat, to end: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: onRing(start))
    for step in 1...120 { path.line(to: onRing(start + (end - start) * CGFloat(step) / 120)) }
    path.lineJoinStyle = .round
    return path
}

/// Light, whatever the Mac's appearance: Finder writes the names of the icons in black over a picture, in dark mode too.
func drawBackground(_ size: CGSize) {
    let all = CGRect(origin: .zero, size: size)
    NSGradient(colors: [color(0xFFF6EA), color(0xFFE3C8), color(0xFFD0AE)])!.draw(in: all, angle: 60)
    NSGradient(colors: [color(0xFFFFFF, 0.75), color(0xFFFFFF, 0)])!.draw(fromCenter: Layout.center, radius: 0, toCenter: Layout.center, radius: 300, options: [])

    // The face of the dial.
    for tick in 0..<60 {
        let isLong = tick % 5 == 0, line = NSBezierPath()
        line.move(to: onRing(CGFloat(tick) * 6, Layout.radius - 22))
        line.line(to: onRing(CGFloat(tick) * 6, Layout.radius - (isLong ? 32 : 27)))
        line.lineWidth = isLong ? 1.5 : 1
        line.lineCapStyle = .round
        color(0xB4530A, isLong ? 0.34 : 0.18).setStroke()
        line.stroke()
    }
    let track = arc(from: 0, to: 360)
    track.lineWidth = 13
    color(0xF97316, 0.13).setStroke()
    track.stroke()

    // The time that has run, from the app to the folder. It ends in an arrow.
    let start: CGFloat = 33, end: CGFloat = 139
    let run = arc(from: start, to: end)
    run.lineWidth = 13
    run.lineCapStyle = .round
    let tip = onRing(end + 9.5), base = onRing(end - 1)
    let along = CGVector(dx: tip.x - base.x, dy: tip.y - base.y), length = hypot(along.dx, along.dy)
    let side = CGVector(dx: -along.dy / length * 14, dy: along.dx / length * 14)
    let head = NSBezierPath()
    head.move(to: tip)
    head.line(to: CGPoint(x: base.x + side.dx, y: base.y + side.dy))
    head.line(to: CGPoint(x: base.x - side.dx, y: base.y - side.dy))
    head.close()
    head.lineJoinStyle = .round
    head.lineWidth = 6

    let context = NSGraphicsContext.current!.cgContext
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: color(0xEA580C, 0.35).cgColor)
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    color(0xFF7A00).set()
    run.stroke()
    head.fill()
    head.stroke()
    context.setBlendMode(.sourceAtop)
    NSGradient(colors: [color(0xFFB000), color(0xFF7A00), color(0xFF5200)])!.draw(in: CGRect(x: onRing(start).x - 10, y: 0, width: onRing(end + 10).x - onRing(start).x + 20, height: size.height), angle: 0)
    context.endTransparencyLayer()
    context.restoreGState()

    func write(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight, _ ink: NSColor, y: CGFloat) {
        let line = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: ink])
        let width = line.size()
        line.draw(at: CGPoint(x: Layout.center.x - width.width / 2, y: y - width.height / 2))
    }
    write("Drag to install", 19, .semibold, color(0x5A2A0A), y: Layout.center.y - 10)
    write("Drop Stint on the folder", 11.5, .regular, color(0x5A2A0A, 0.75), y: Layout.center.y + 13)
}

func background(to file: URL) throws {
    // Taller than the window, in case Finder's title bar is lower on another version of macOS.
    let size = CGSize(width: Layout.window.width, height: Layout.window.height + 40)
    let images = try [1, 2].map { scale in
        guard let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                           isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB) else { throw Problem("no bitmap") }
        image.size = size
        let context = NSGraphicsContext(bitmapImageRep: image)!.cgContext
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        drawBackground(size)
        NSGraphicsContext.current = nil
        return image
    }
    guard let data = NSBitmapImageRep.tiffRepresentationOfImageReps(in: images, using: .lzw, factor: 0) else { throw Problem("no TIFF") }
    try data.write(to: file)
}

// MARK: - The window

extension Data {
    mutating func add(_ number: Int) { Swift.withUnsafeBytes(of: UInt32(number).bigEndian) { append(contentsOf: $0) } }
    mutating func add(code: String) { append(contentsOf: code.utf8) }
    mutating func pad(to size: Int) { append(Data(count: size - count)) }
}

struct Record {
    let file: String, what: String, type: String, value: Data

    static func blob(_ file: String, _ what: String, _ value: Data) -> Record {
        var data = Data()
        data.add(value.count)
        return Record(file: file, what: what, type: "blob", value: data + value)
    }

    static func place(_ file: String, _ point: CGPoint) -> Record {
        var data = Data()
        data.add(Int(point.x))
        data.add(Int(point.y))
        return .blob(file, "Iloc", data + [255, 255, 255, 255, 255, 255, 0, 0])
    }

    var data: Data {
        var data = Data()
        data.add(file.utf16.count)
        for unit in file.utf16 { data.append(contentsOf: [UInt8(unit >> 8), UInt8(unit & 255)]) }
        data.add(code: what)
        data.add(code: type)
        return data + value
    }
}

/// A .DS_Store with a single page: a header, the table of blocks, and one leaf that holds every record.
func store(_ records: [Record]) throws -> Data {
    let sorted = records.sorted { ($0.file.lowercased(), $0.what) < ($1.file.lowercased(), $1.what) }
    var leaf = Data()
    leaf.add(0)
    leaf.add(sorted.count)
    for record in sorted { leaf.append(record.data) }
    guard leaf.count <= 4096 else { throw Problem("the window settings don't fit in one page") }

    var tree = Data()
    for number in [2, 0, sorted.count, 1, 4096] { tree.add(number) }

    // Each address is an offset plus the power of two of the block's size: 2048, 32 and 4096 bytes.
    var table = Data()
    table.add(3)
    table.add(0)
    for address in [2048 | 11, 32 | 5, 4096 | 12] { table.add(address) }
    table.append(Data(count: (256 - 3) * 4))
    table.add(1)
    table.append(4)
    table.add(code: "DSDB")
    table.add(1)
    let taken: Set<Int> = [0, 1, 2, 3, 4, 5, 11, 12, 31]
    for power in 0..<32 {
        table.add(taken.contains(power) ? 0 : 1)
        if !taken.contains(power) { table.add(1 << power) }
    }

    var file = Data()
    file.add(code: "Bud1")
    for number in [2048, table.count, 2048] { file.add(number) }
    file.pad(to: 32)
    file.append(tree)
    file.pad(to: 2048)
    file.append(table)
    file.pad(to: 4096)
    file.append(leaf)
    file.pad(to: 8192)
    return Data([0, 0, 0, 1]) + file
}

/// Finder finds the background through an alias. The calls that make one are old, and Swift no longer lists them.
func alias(to file: URL) throws -> Data {
    typealias MakeRef = @convention(c) (UnsafePointer<CChar>, UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Int32
    typealias NewAlias = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer, UnsafeMutablePointer<UnsafeMutablePointer<UnsafeMutableRawPointer>?>) -> Int16
    typealias AliasSize = @convention(c) (UnsafeMutablePointer<UnsafeMutableRawPointer>) -> Int
    let system = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_NOW)
    guard let makeRef = dlsym(system, "FSPathMakeRef"), let newAlias = dlsym(system, "FSNewAlias"), let aliasSize = dlsym(system, "GetAliasSize") else { throw Problem("this macOS can't make aliases any more") }
    var ref = [UInt8](repeating: 0, count: 80), handle: UnsafeMutablePointer<UnsafeMutableRawPointer>?
    guard unsafeBitCast(makeRef, to: MakeRef.self)(file.path, &ref, nil) == 0, unsafeBitCast(newAlias, to: NewAlias.self)(nil, ref, &handle) == 0, let handle else { throw Problem("no alias to \(file.path)") }
    return try withoutImagePath([UInt8](Data(bytes: handle.pointee, count: unsafeBitCast(aliasSize, to: AliasSize.self)(handle))))
}

/// An alias also notes where the disk image itself was when it was made: a folder on the Mac that built it, which is nobody's business.
/// After a header of fixed size come the notes, each with a kind, a length and an even number of bytes.
func withoutImagePath(_ alias: [UInt8]) throws -> Data {
    func number(_ place: Int) -> Int { Int(alias[place]) << 8 | Int(alias[place + 1]) }
    let headers = [2: 150, 3: 58], imagePath = 20, end = 0xFFFF
    guard alias.count > 8, number(4) == alias.count, var place = headers[number(6)] else { throw Problem("this kind of alias is new") }
    var kept = Array(alias[..<place])
    while true {
        guard place + 4 <= alias.count else { throw Problem("the alias ends too early") }
        let kind = number(place), next = place + 4 + (number(place + 2) + 1) / 2 * 2
        guard next <= alias.count else { throw Problem("the alias ends too early") }
        if kind != imagePath { kept += alias[place..<next] }
        if kind == end { break }
        place = next
    }
    kept[4] = UInt8(kept.count >> 8)
    kept[5] = UInt8(kept.count & 255)
    return Data(kept)
}

func window(on volume: URL) throws {
    func plist(_ values: [String: Any]) throws -> Data { try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0) }
    let hidden = CGPoint(x: Layout.center.x, y: 900)        // for people who show hidden files
    let look = try plist([
        "viewOptionsVersion": 1, "arrangeBy": "none", "iconSize": Double(Layout.icon), "textSize": Double(Layout.textSize), "labelOnBottom": true, "showIconPreview": true, "showItemInfo": false,
        "gridSpacing": 100.0, "gridOffsetX": 0.0, "gridOffsetY": 0.0, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
        "backgroundType": 2, "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0, "backgroundImageAlias": try alias(to: volume.appending(path: ".background/background.tiff")),
    ])
    let frame = try plist([
        "WindowBounds": "{{240, 180}, {\(Int(Layout.window.width)), \(Int(Layout.window.height + Layout.titleBar))}}",
        "ShowSidebar": false, "ContainerShowSidebar": false, "ShowToolbar": false, "ShowTabView": false, "ShowStatusBar": false, "ShowPathbar": false, "PreviewPaneVisibility": false, "SidebarWidth": 0,
    ])
    var version = Data()
    version.add(1)
    try store([
        .blob(".", "bwsp", frame), .blob(".", "icvp", look), Record(file: ".", what: "vSrn", type: "long", value: version),
        .place("Stint.app", Layout.app), .place("Applications", Layout.folder), .place(".background", hidden), .place(".VolumeIcon.icns", hidden), .place(".DS_Store", hidden),
    ]).write(to: volume.appending(path: ".DS_Store"))

    // "Has its own icon", which Finder then reads from .VolumeIcon.icns.
    var info = [UInt8](repeating: 0, count: 32)
    info[8] = 4
    guard setxattr(volume.path, "com.apple.FinderInfo", info, info.count, 0, 0) == 0 else { throw Problem("the volume icon can't be set") }
}

do {
    let words = CommandLine.arguments
    switch words.count == 3 ? words[1] : "" {
    case "background": try background(to: URL(filePath: words[2]))
    case "window": try window(on: URL(filePath: words[2]))
    default: throw Problem("usage: DiskImage background <file.tiff> | DiskImage window <mounted volume>")
    }
} catch {
    FileHandle.standardError.write(Data("DiskImage: \(error)\n".utf8))
    exit(1)
}
