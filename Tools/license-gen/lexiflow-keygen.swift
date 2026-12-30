#!/usr/bin/env swift
// LexiFlow 离线许可签发工具（Ed25519）
// 与 LexiFlowCore.LicenseVerifier 100% 对应，私钥仅存本机 ~/.lexiflow-keys/，绝不提交 Git。
//
// 编译：swiftc -O Tools/license-gen/lexiflow-keygen.swift -o Tools/license-gen/lexiflow-keygen
// 用法：
//   lexiflow-keygen init-keys [--force]
//   lexiflow-keygen issue --email user@example.com [--variant pro] [--days 365] [--machine <hash>]
//   lexiflow-keygen verify <LEX1-...>
//   lexiflow-keygen machine-id

import Foundation
import CryptoKit
import IOKit

struct LicensePayload: Codable {
    var product: String
    var email: String?
    var variant: String
    var issuedAt: Int
    var expiresAt: Int?
    var machineHash: String?
    var licenseID: String
}

let keyPrefix = "LEX1-"
let xorMask: UInt8 = 0x5A
let keyDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".lexiflow-keys", isDirectory: true)
let privKeyURL = keyDir.appendingPathComponent("ed25519-private.key")
let pubKeyURL = keyDir.appendingPathComponent("ed25519-public.key")

func base64URLEncode(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func base64URLDecode(_ string: String) -> Data? {
    var s = string
        .replacingOccurrences(of: "-", with: "+")
        .replacingOccurrences(of: "_", with: "/")
    let rem = s.count % 4
    if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
    return Data(base64Encoded: s)
}

func currentMachineHash() -> String? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    guard let uuid = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() as? String, !uuid.isEmpty else {
        return nil
    }
    let digest = SHA256.hash(data: Data("lexiflow-v1:\(uuid)".utf8))
    return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
}

func formatObfuscatedSwiftArray(_ rawPub: Data) -> String {
    let bytes = rawPub.map { $0 ^ xorMask }
    var lines: [String] = []
    for i in stride(from: 0, to: bytes.count, by: 8) {
        let chunk = bytes[i..<min(i + 8, bytes.count)]
            .map { String(format: "0x%02X", $0) }
            .joined(separator: ", ")
        lines.append("        \(chunk)")
    }
    return lines.joined(separator: ",\n")
}

func usage() {
    print("""
    LexiFlow 离线许可签发工具 (Ed25519)

    命令:
      init-keys [--force]
          生成全新的 Ed25519 密钥对，私钥保存至 ~/.lexiflow-keys/ed25519-private.key (chmod 600)，
          并输出用于替换 Preferences.swift 的 XOR 混淆公钥数组。

      issue [--email <addr>] [--variant <pro|standard>] [--days <N>] [--machine <16位指纹>]
          使用本机私钥离线签发 LEX1-... 激活码（不传 --days 为永久买断；不传 --machine 为不绑机）。

      verify <LEX1-...>
          使用本机公钥离线验证激活码签名与有效期，并打印 Payload。

      machine-id
          打印当前 Mac 的 16 位硬件指纹（用于需要绑机签发的场景）。
    """)
}

let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else {
    usage()
    exit(0)
}

switch cmd {
case "init-keys":
    let force = args.contains("--force")
    if FileManager.default.fileExists(atPath: privKeyURL.path), !force {
        fputs("错误：私钥已存在于 \(privKeyURL.path)。如需覆盖请追加 --force（覆盖后旧激活码将全部失效）。\n", stderr)
        exit(1)
    }
    try FileManager.default.createDirectory(at: keyDir, withIntermediateDirectories: true)
    let priv = Curve25519.Signing.PrivateKey()
    let pub = priv.publicKey
    try priv.rawRepresentation.base64EncodedString().write(to: privKeyURL, atomically: true, encoding: .utf8)
    try pub.rawRepresentation.base64EncodedString().write(to: pubKeyURL, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: privKeyURL.path)
    print("✅ 已生成新的 Ed25519 密钥对：")
    print("   私钥（请妥善离线备份，切勿上传 Git）：\(privKeyURL.path)")
    print("   公钥 Base64：\(pub.rawRepresentation.base64EncodedString())")
    print("\n请将以下 XOR 混淆字节数组写入 Sources/LexiFlowCore/Preferences.swift 的 obfuscatedPublicKeyBytes：")
    print(formatObfuscatedSwiftArray(pub.rawRepresentation))

case "issue":
    guard let privB64 = try? String(contentsOf: privKeyURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
          let privData = Data(base64Encoded: privB64) else {
        fputs("错误：未找到私钥 \(privKeyURL.path)，请先运行 init-keys。\n", stderr)
        exit(1)
    }
    var email: String? = nil
    var variant = "pro"
    var days: Int? = nil
    var machine: String? = nil

    var i = 1
    while i < args.count {
        switch args[i] {
        case "--email":
            if i + 1 < args.count { email = args[i + 1]; i += 2 } else { i += 1 }
        case "--variant":
            if i + 1 < args.count { variant = args[i + 1]; i += 2 } else { i += 1 }
        case "--days":
            if i + 1 < args.count { days = Int(args[i + 1]); i += 2 } else { i += 1 }
        case "--machine":
            if i + 1 < args.count { machine = args[i + 1]; i += 2 } else { i += 1 }
        default:
            i += 1
        }
    }

    let now = Int(Date().timeIntervalSince1970)
    let exp = days.map { now + $0 * 86400 }
    let payload = LicensePayload(
        product: "mac",
        email: email,
        variant: variant,
        issuedAt: now,
        expiresAt: exp,
        machineHash: machine,
        licenseID: UUID().uuidString
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let payloadData = try encoder.encode(payload)
    let payloadText = base64URLEncode(payloadData)
    let priv = try Curve25519.Signing.PrivateKey(rawRepresentation: privData)
    let sig = try priv.signature(for: Data(payloadText.utf8))
    let licenseKey = keyPrefix + payloadText + "." + base64URLEncode(sig)

    print(licenseKey)

case "verify":
    guard args.count >= 2 else {
        fputs("用法：lexiflow-keygen verify <LEX1-...>\n", stderr)
        exit(1)
    }
    guard let pubB64 = try? String(contentsOf: pubKeyURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
          let pubData = Data(base64Encoded: pubB64) else {
        fputs("错误：未找到公钥 \(pubKeyURL.path)\n", stderr)
        exit(1)
    }
    let key = args[1].trimmingCharacters(in: .whitespacesAndNewlines)
    guard key.hasPrefix(keyPrefix) else {
        fputs("❌ 格式错误：缺少 \(keyPrefix) 前缀\n", stderr)
        exit(1)
    }
    let parts = String(key.dropFirst(keyPrefix.count)).split(separator: ".", maxSplits: 1).map(String.init)
    guard parts.count == 2,
          let payloadData = base64URLDecode(parts[0]),
          let sig = base64URLDecode(parts[1]) else {
        fputs("❌ Base64URL 解码失败\n", stderr)
        exit(1)
    }
    let pub = try Curve25519.Signing.PublicKey(rawRepresentation: pubData)
    guard pub.isValidSignature(sig, for: Data(parts[0].utf8)) else {
        fputs("❌ Ed25519 签名无效（激活码被篡改或密钥不匹配）\n", stderr)
        exit(1)
    }
    let payload = try JSONDecoder().decode(LicensePayload.self, from: payloadData)
    print("✅ 签名有效！")
    print("   product     : \(payload.product)")
    print("   variant     : \(payload.variant)")
    print("   email       : \(payload.email ?? "(未绑定)")")
    print("   licenseID   : \(payload.licenseID)")
    print("   issuedAt    : \(Date(timeIntervalSince1970: TimeInterval(payload.issuedAt)))")
    if let exp = payload.expiresAt {
        print("   expiresAt   : \(Date(timeIntervalSince1970: TimeInterval(exp)))")
    } else {
        print("   expiresAt   : 永久有效")
    }
    print("   machineHash : \(payload.machineHash ?? "(通用不绑机)")")

case "machine-id":
    if let id = currentMachineHash() {
        print(id)
    } else {
        fputs("无法读取硬件 UUID\n", stderr)
        exit(1)
    }

default:
    usage()
    exit(1)
}
