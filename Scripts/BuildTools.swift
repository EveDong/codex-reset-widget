import CoreGraphics
import Darwin
import Foundation
import ImageIO

// This helper is compiled into a fresh .build/.reset-watch.* directory.
// All paths are determined by the build layout, never by user-supplied paths.
private let arguments = CommandLine.arguments
private let build = URL(fileURLWithPath: ".build", isDirectory: true).standardizedFileURL
private let stage = URL(fileURLWithPath: arguments[0]).deletingLastPathComponent().standardizedFileURL
private let app = stage.appendingPathComponent("Reset Watch.app", isDirectory: true)

private func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data(("Build failed: " + reason + "\n").utf8))
    exit(1)
}

// Each ICNS element uses a four-byte tag and a big-endian size including its header.
private func element(_ tag: String, _ payload: Data) -> Data {
    var data = Data(tag.utf8)
    withUnsafeBytes(of: UInt32(payload.count + 8).bigEndian) { data.append(contentsOf: $0) }
    data.append(payload)
    return data
}

private func makeIcon() throws {
    let input = URL(fileURLWithPath: "Resources/AppIcon.png")
    guard let source = CGImageSourceCreateWithURL(input as CFURL, nil) else {
        fail("Cannot read AppIcon.png.")
    }
    let sizes = [
        ("icp4", 16), ("ic11", 32), ("icp5", 32), ("ic12", 64),
        ("ic07", 128), ("ic13", 256), ("ic08", 256), ("ic14", 512),
        ("ic09", 512), ("ic10", 1024),
    ]
    var body = Data()
    for (tag, pixels) in sizes {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        let png = NSMutableData()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            image.width == pixels, image.height == pixels,
            let writer = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)
        else { fail("Cannot create the \(pixels) px icon.") }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else { fail("Cannot encode \(tag).") }
        body.append(element(tag, png as Data))
    }
    let destination = app.appendingPathComponent("Contents/Resources/ResetWatch.icns")
    try element("icns", body).write(to: destination, options: .withoutOverwriting)
}

// Both paths are on the same volume. A failed rename leaves the old app intact.
private func publish(previous: String) {
    let destination = build.appendingPathComponent("Reset Watch.app", isDirectory: true)
    let flags: UInt32
    if previous == "new" {
        flags = UInt32(RENAME_EXCL)
    } else {
        var info = stat()
        guard lstat(destination.path, &info) == 0,
            info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
            String(info.st_ino) == previous
        else { fail("The destination changed during verification.") }
        flags = UInt32(RENAME_SWAP)
    }
    if renamex_np(app.path, destination.path, flags) != 0 {
        fail("Cannot publish Reset Watch.app. " + String(cString: strerror(errno)))
    }
}

guard stage.deletingLastPathComponent().path == build.path,
    stage.lastPathComponent.hasPrefix(".reset-watch.")
else { fail("Invalid staging directory.") }
if arguments.count == 2 && arguments[1] == "icon" {
    try makeIcon()
} else if arguments.count == 3 && arguments[1] == "publish" {
    publish(previous: arguments[2])
} else {
    fail("Use Scripts/build.sh.")
}
