import SwiftUI
import PhotosUI
import Compression
import ImageIO
import UniformTypeIdentifiers

struct Badge: View {
    let record: Record
    var body: some View {
        Group {
            if let data = record.icon, let image = UIImage(data:data) {
                Image(uiImage:image).resizable().scaledToFill()
            } else if record.name.lowercased() == "siderain" {
                Image("RainBadge").resizable()
            } else {
                ZStack {
                    Color.secondary.opacity(0.14)
                    Text(String(record.name.prefix(1))).font(.headline)
                }
            }
        }.frame(width:40,height:40).clipShape(RoundedRectangle(cornerRadius:10,style:.continuous))
        .accessibilityHidden(true)
    }
}

// Read only standalone PNGs in Payload/*.app, never extract files to disk.
enum IPA {
    static func image(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom:url)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        let invalid = CocoaError(.fileReadCorruptFile)
        func read(_ pos:Int,_ count:Int) throws -> Data {
            guard pos >= 0, count > 0, count <= 16777216, UInt64(pos+count) <= size else { throw invalid }
            try handle.seek(toOffset: UInt64(pos))
            guard let data = try handle.read(upToCount:count), data.count == count else { throw invalid }
            return data
        }
        guard size >= 22, size < 4294967296 else { throw invalid }
        let len = min(Int(size),65557)
        let tail = try read(Int(size)-len,len)
        guard let end = tail.range(of:Data([80,75,5,6]),options:.backwards)?.lowerBound, end+22 <= len else { throw invalid }
        let dir = try read(tail.uint(end+16,4),tail.uint(end+12,4))
        var i = 0
        var choices: [(Int,Int)] = []
        while i+46 <= dir.count && dir.uint(i,4) == 0x02014b50 {
            let n = dir.uint(i+28,2)
            guard i+46+n <= dir.count else { throw invalid }
            let path = String(decoding:dir[(i+46)..<(i+46+n)],as:UTF8.self).lowercased().split(separator:"/")
            if path.count == 3, path[0] == "payload", path[1].hasSuffix(".app"),
               path[2].hasSuffix(".png"), path[2].contains("icon"), !path[2].contains("ipad") {
                let score = (path[2].hasPrefix("appicon60x60") ? 10 : 0) + (path[2].contains("@3x") ? 3 : 0)
                choices.append((score,i))
            }
            i += 46+n+dir.uint(i+30,2)+dir.uint(i+32,2)
        }
        for (_,p) in choices.sorted(by:{$0.0 > $1.0}).prefix(6) {
            let offset = dir.uint(p+42,4), length = dir.uint(p+24,4)
            guard length > 0, length <= 4194304, dir.uint(p+8,2) & 1 == 0 else { continue }
            let h = try read(offset,30)
            guard h.uint(0,4) == 0x04034b50 else { continue }
            let input = try read(offset+30+h.uint(26,2)+h.uint(28,2),dir.uint(p+20,4))
            let bytes: Data
            switch dir.uint(p+10,2) {
            case 0: bytes = input
            case 8:
                var buf = [UInt8](repeating:0,count:length+1)
                let written = input.withUnsafeBytes { raw in
                    compression_decode_buffer(&buf,length+1,raw.bindMemory(to:UInt8.self).baseAddress!,input.count,nil,COMPRESSION_ZLIB)
                }
                guard written == length else { continue }
                bytes = Data(buf.prefix(length))
            default: continue
            }
            if let icon = thumbnail(bytes) { return icon }
        }
        throw invalid
    }
    static func thumbnail(_ data:Data) -> Data? {
        let opts: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                     kCGImageSourceCreateThumbnailWithTransform:true,
                                     kCGImageSourceThumbnailMaxPixelSize:160]
        guard let src = CGImageSourceCreateWithData(data as CFData,nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src,0,opts as CFDictionary) else { return nil }
        return UIImage(cgImage:img).pngData()
    }
}
private extension Data {
    func uint(_ pos:Int,_ n:Int) -> Int {
        (0..<n).reduce(0) { $0 | (Int(self[pos+$1]) << ($1*8)) }
    }
}

struct IconPicker: View {
    @Binding var icon: Data?
    @Binding var warning: String
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var busy = false
    var body: some View {
        Section("应用图标") {
            if let data = icon, let ui = UIImage(data:data) {
                Image(uiImage:ui).resizable().scaledToFill().frame(width:52,height:52).clipShape(RoundedRectangle(cornerRadius:12))
                Button("移除图标",role:.destructive) { icon = nil }
            }
            if busy { ProgressView("正在读取图标") }
            Button("从 IPA 提取图标") { importing = true }
            PhotosPicker("从相册选择", selection:$photo, matching:.images)
        }.disabled(busy)
        .fileImporter(isPresented:$importing,allowedContentTypes:[.item]) { result in
            guard let url = try? result.get() else { return }
            busy = true
            Task {
                defer { busy = false }
                if let data = await Task.detached(operation:{try? IPA.image(url)}).value { icon = data }
                else { warning = "未找到可读取的独立图标，请从相册选择图片。" }
            }
        }
        .onChange(of:photo) { _, pick in
            guard let pick else { return }
            busy = true
            Task {
                defer { busy = false; photo = nil }
                if let raw = try? await pick.loadTransferable(type:Data.self), let thumb = IPA.thumbnail(raw) { icon = thumb }
                else { warning = "无法读取图片，请重新选择。" }
            }
        }
    }
}
