import Foundation
import UIKit

public enum AttachmentHelper {
    public static func fromImageData(_ raw: Data, name: String = "image.jpg") -> AgentAttachment? {
        guard let img = UIImage(data: raw),
              let jpeg = img.jpegData(compressionQuality: 0.78) else { return nil }
        return AgentAttachment(
            fileName: name,
            mimeType: "image/jpeg",
            base64Data: jpeg.base64EncodedString(),
            textPreview: nil,
            isImage: true
        )
    }

    public static func fromFileURL(_ url: URL) throws -> AgentAttachment {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()

        if ["jpg", "jpeg", "png", "webp", "heic"].contains(ext) {
            if let att = fromImageData(data, name: name) { return att }
        }

        if ext == "pdf" {
            if data.count > 10 * 1024 * 1024 {
                throw NSError(domain: "Attachment", code: 1, userInfo: [NSLocalizedDescriptionKey: "حجم ملف PDF يتجاوز 10MB."])
            }
            return AgentAttachment(
                fileName: name,
                mimeType: "application/pdf",
                base64Data: data.base64EncodedString(),
                textPreview: nil,
                isImage: false
            )
        }

        if ext == "ipa" || ext == "zip" {
            let summary = inspectZipSummary(data: data, fileName: name)
            return AgentAttachment(
                fileName: name,
                mimeType: "text/plain",
                base64Data: nil,
                textPreview: summary,
                isImage: false
            )
        }

        if let text = String(data: data, encoding: .utf8) {
            return AgentAttachment(
                fileName: name,
                mimeType: "text/plain",
                base64Data: nil,
                textPreview: String(text.prefix(24000)),
                isImage: false
            )
        }

        return AgentAttachment(
            fileName: name,
            mimeType: "text/plain",
            base64Data: nil,
            textPreview: "ملف ثنائي (\(name)) بحجم \(data.count) بايت.",
            isImage: false
        )
    }

    private static func inspectZipSummary(data: Data, fileName: String) -> String {
        guard data.count >= 22, data[0] == 0x50, data[1] == 0x4B else {
            return "ملف \(fileName) بحجم \(data.count) بايت لا يحمل ترويسة ZIP/IPA صالحة."
        }
        let searchStart = max(0, data.count - 65557)
        var eocdOffset: Int?
        var i = data.count - 22
        while i >= searchStart {
            if data[i] == 0x50 && data[i+1] == 0x4B && data[i+2] == 0x05 && data[i+3] == 0x06 {
                eocdOffset = i; break
            }
            i -= 1
        }
        guard let eocd = eocdOffset else { return "أرشيف \(fileName) تالف أو ناقص." }
        func u16(_ off: Int) -> UInt16 { UInt16(data[off]) | (UInt16(data[off+1]) << 8) }
        func u32(_ off: Int) -> UInt32 {
            UInt32(data[off]) | (UInt32(data[off+1]) << 8) | (UInt32(data[off+2]) << 16) | (UInt32(data[off+3]) << 24)
        }
        let total = Int(u16(eocd + 10))
        var ptr = Int(u32(eocd + 16))
        var entries: [String] = []
        var appBundle = "غير معروف"
        var hasPlist = false
        var count = 0
        while count < total && ptr + 46 <= data.count {
            guard u32(ptr) == 0x02014B50 else { break }
            let nLen = Int(u16(ptr + 28)), eLen = Int(u16(ptr + 30)), cLen = Int(u16(ptr + 32))
            if ptr + 46 + nLen <= data.count,
               let name = String(data: data.subdata(in: (ptr + 46)..<(ptr + 46 + nLen)), encoding: .utf8) {
                if entries.count < 30 { entries.append(name) }
                if name.hasPrefix("Payload/") {
                    let parts = name.split(separator: "/")
                    if parts.count >= 2 && parts[1].hasSuffix(".app") {
                        appBundle = String(parts[1])
                        if parts.count == 3 && parts[2] == "Info.plist" { hasPlist = true }
                    }
                }
            }
            ptr += 46 + nLen + eLen + cLen
            count += 1
        }
        return "تقرير أرشيف \(fileName) (قراءة فقط):\nالحجم: \(data.count) بايت\nعدد الملفات: \(total)\nالحزمة: \(appBundle)\nInfo.plist: \(hasPlist ? "موجود" : "غير موجود")\nعينة الملفات:\n" + entries.joined(separator: "\n")
    }
}
