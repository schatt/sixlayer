//
//  CompiledCoreMLModelStore813Tests.swift
//  SixLayerFrameworkUnitTests
//
//  A compiled .mlmodelc reaches loadCoreMLModel from iCloud or https (#813).
//

import Foundation
import Testing
@testable import SixLayerFramework

#if !os(watchOS)
import CoreML
#endif

@Suite("Compiled Core ML model store (#813)")
struct CompiledCoreMLModelStore813Tests {

    @Test func transportFollowsPlatformICloudSupport() {
        #expect(compiledModelICloudTransport(for: .iOS) == .iCloudDrive)
        #expect(compiledModelICloudTransport(for: .macOS) == .iCloudDrive)
        #expect(compiledModelICloudTransport(for: .watchOS) == .cloudKit)
        #expect(compiledModelICloudTransport(for: .tvOS) == .cloudKit)
        #expect(compiledModelICloudTransport(for: .visionOS) == .cloudKit)
    }

    @Test func httpURLIsRejectedBeforeAnyRequest() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let client = ScriptedHTTPClient(responses: [])
        let url = URL(string: "http://example.com/Panel.mlmodelc.zip")!
        await #expect(throws: CompiledCoreMLModelStoreError.unsupportedURL(url)) {
            try await localCompiledCoreMLModelURL(
                from: .https(url),
                cacheRoot: root.url,
                httpClient: client
            )
        }
        #expect(client.requests.isEmpty)
    }

    @Test func httpsZipExpandsToALocalCompiledPackage() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let zip = storeZip([
            ("Panel.mlmodelc/marker.txt", Data("v1".utf8)),
        ])
        let client = ScriptedHTTPClient(responses: [
            CompiledModelHTTPResponse(statusCode: 200, eTag: "\"v1\"", lastModified: "Mon, 01 Jan 2024 00:00:00 GMT", body: zip),
        ])
        let remote = URL(string: "https://example.com/Panel.mlmodelc.zip")!
        let local = try await localCompiledCoreMLModelURL(
            from: .https(remote),
            cacheRoot: root.url,
            httpClient: client
        )
        #expect(local.isFileURL)
        #expect(local.pathExtension == "mlmodelc")
        #expect(local.path.hasPrefix(root.url.path))
        #expect(local != remote)
        let marker = try String(contentsOf: local.appendingPathComponent("marker.txt"), encoding: .utf8)
        #expect(marker == "v1")
        let request = try #require(client.requests.first)
        #expect(request.value(forHTTPHeaderField: "If-None-Match") == nil)
        #expect(FileManager.default.fileExists(
            atPath: local.deletingLastPathComponent().appendingPathComponent("validators.json").path
        ))
    }

    @Test func conditionalRequestKeepsTheCacheOnNotModified() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let first = storeZip([("Panel.mlmodelc/marker.txt", Data("v1".utf8))])
        let client = ScriptedHTTPClient(responses: [
            CompiledModelHTTPResponse(statusCode: 200, eTag: "\"v1\"", lastModified: "Mon, 01 Jan 2024 00:00:00 GMT", body: first),
            CompiledModelHTTPResponse(statusCode: 304, eTag: "\"v1\"", lastModified: "Mon, 01 Jan 2024 00:00:00 GMT", body: Data("not a zip".utf8)),
        ])
        let remote = URL(string: "https://example.com/Panel.mlmodelc.zip")!
        let loaded = try await localCompiledCoreMLModelURL(from: .https(remote), cacheRoot: root.url, httpClient: client)
        let again = try await localCompiledCoreMLModelURL(from: .https(remote), cacheRoot: root.url, httpClient: client)
        #expect(again == loaded)
        let marker = try String(contentsOf: again.appendingPathComponent("marker.txt"), encoding: .utf8)
        #expect(marker == "v1")
        let second = try #require(client.requests.dropFirst().first)
        #expect(second.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"")
        #expect(second.value(forHTTPHeaderField: "If-Modified-Since") == "Mon, 01 Jan 2024 00:00:00 GMT")
    }

    @Test func changedZipReplacesTheCachedPackage() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let client = ScriptedHTTPClient(responses: [
            CompiledModelHTTPResponse(statusCode: 200, eTag: "\"v1\"", body: storeZip([
                ("Panel.mlmodelc/marker.txt", Data("v1".utf8)),
            ])),
            CompiledModelHTTPResponse(statusCode: 200, eTag: "\"v2\"", body: storeZip([
                ("Panel.mlmodelc/marker.txt", Data("v2".utf8)),
            ])),
        ])
        let remote = URL(string: "https://example.com/Panel.mlmodelc.zip")!
        _ = try await localCompiledCoreMLModelURL(from: .https(remote), cacheRoot: root.url, httpClient: client)
        let updated = try await localCompiledCoreMLModelURL(from: .https(remote), cacheRoot: root.url, httpClient: client)
        let marker = try String(contentsOf: updated.appendingPathComponent("marker.txt"), encoding: .utf8)
        #expect(marker == "v2")
    }

    @Test func failedFreshnessCheckLoadsTheCachedPackage() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let client = ScriptedHTTPClient(responses: [
            CompiledModelHTTPResponse(statusCode: 200, eTag: "\"v1\"", body: storeZip([
                ("Panel.mlmodelc/marker.txt", Data("v1".utf8)),
            ])),
        ])
        client.failAfter = 1
        let remote = URL(string: "https://example.com/Panel.mlmodelc.zip")!
        let loaded = try await localCompiledCoreMLModelURL(from: .https(remote), cacheRoot: root.url, httpClient: client)
        let again = try await localCompiledCoreMLModelURL(from: .https(remote), cacheRoot: root.url, httpClient: client)
        #expect(again == loaded)
        let marker = try String(contentsOf: again.appendingPathComponent("marker.txt"), encoding: .utf8)
        #expect(marker == "v1")
    }

    @Test func invalidReplacementZipDoesNotDestroyTheCache() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let client = ScriptedHTTPClient(responses: [
            CompiledModelHTTPResponse(statusCode: 200, eTag: "\"v1\"", body: storeZip([
                ("Panel.mlmodelc/marker.txt", Data("v1".utf8)),
            ])),
            CompiledModelHTTPResponse(statusCode: 200, eTag: "\"bad\"", body: Data("not a zip".utf8)),
        ])
        let remote = URL(string: "https://example.com/Panel.mlmodelc.zip")!
        let loaded = try await localCompiledCoreMLModelURL(from: .https(remote), cacheRoot: root.url, httpClient: client)
        await #expect(throws: CompiledCoreMLModelStoreError.self) {
            try await localCompiledCoreMLModelURL(from: .https(remote), cacheRoot: root.url, httpClient: client)
        }
        let marker = try String(contentsOf: loaded.appendingPathComponent("marker.txt"), encoding: .utf8)
        #expect(marker == "v1")
    }

    @Test func deflateZipExpands() throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let payload = Data("deflated-marker".utf8)
        let compressed = try payload.compressed(using: .zlib)
        let zip = deflateZip(name: "Panel.mlmodelc/marker.txt", compressed: compressed, uncompressed: payload)
        let package = try expandCompiledModelZip(zip, into: root.url)
        let marker = try String(contentsOf: package.appendingPathComponent("marker.txt"), encoding: .utf8)
        #expect(marker == "deflated-marker")
        #expect(package.pathExtension == "mlmodelc")
    }

    @Test func zipEntryThatEscapesIsRejectedAndWritesNothing() throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let destination = root.url.appendingPathComponent("unpack", isDirectory: true)
        let zip = storeZip([
            ("Panel.mlmodelc/marker.txt", Data("v1".utf8)),
            ("../evil.txt", Data("nope".utf8)),
        ])
        #expect(throws: CompiledCoreMLModelStoreError.zipEntryEscapesDestination("../evil.txt")) {
            try expandCompiledModelZip(zip, into: destination)
        }
        #expect(!FileManager.default.fileExists(atPath: root.url.appendingPathComponent("evil.txt").path))
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("Panel.mlmodelc").path))
    }

    @Test func nestedEscapeIsRejected() throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let zip = storeZip([
            ("Panel.mlmodelc/../../evil.txt", Data("nope".utf8)),
        ])
        #expect(throws: CompiledCoreMLModelStoreError.zipEntryEscapesDestination("Panel.mlmodelc/../../evil.txt")) {
            try expandCompiledModelZip(zip, into: root.url)
        }
        #expect(!FileManager.default.fileExists(atPath: root.url.deletingLastPathComponent().appendingPathComponent("evil.txt").path))
    }

    @Test func uncompiledPayloadIsRejected() throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let model = storeZip([("Panel.mlmodel", Data("model".utf8))])
        #expect(throws: CompiledCoreMLModelStoreError.notCompiledPayload) {
            try expandCompiledModelZip(model, into: root.url.appendingPathComponent("model"))
        }
        let package = storeZip([("Panel.mlpackage/Manifest.json", Data("{}".utf8))])
        #expect(throws: CompiledCoreMLModelStoreError.notCompiledPayload) {
            try expandCompiledModelZip(package, into: root.url.appendingPathComponent("package"))
        }
    }

    @Test func iCloudDriveCopiesACurrentPackageOutOfTheContainer() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let container = root.url.appendingPathComponent("ubiquity", isDirectory: true)
        let package = try makePackage(marker: "drive", in: container)
        let transfer = ScriptedUbiquitousTransfer(state: .current)
        let cache = root.url.appendingPathComponent("cache", isDirectory: true)
        let local = try await localCompiledCoreMLModelURL(
            from: .iCloudDrive(package),
            cacheRoot: cache,
            ubiquitous: transfer
        )
        #expect(local.pathExtension == "mlmodelc")
        #expect(local.path.hasPrefix(cache.path))
        #expect(!local.path.hasPrefix(container.path))
        #expect(local != package)
        let marker = try String(contentsOf: local.appendingPathComponent("marker.txt"), encoding: .utf8)
        #expect(marker == "drive")
        #expect(transfer.downloadCount == 0)
    }

    @Test func iCloudDriveDownloadsBeforeCopying() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let package = try makePackage(marker: "after-download", in: root.url.appendingPathComponent("ubiquity"))
        let transfer = ScriptedUbiquitousTransfer(state: .notDownloaded, becomeCurrentOnDownload: true)
        let cache = root.url.appendingPathComponent("cache", isDirectory: true)
        let local = try await localCompiledCoreMLModelURL(
            from: .iCloudDrive(package),
            cacheRoot: cache,
            ubiquitous: transfer,
            downloadWait: UbiquitousDownloadWait(attempts: 3, sleepNanoseconds: 0)
        )
        #expect(transfer.downloadCount == 1)
        #expect(local.path.hasPrefix(cache.path))
        let marker = try String(contentsOf: local.appendingPathComponent("marker.txt"), encoding: .utf8)
        #expect(marker == "after-download")
    }

    @Test func iCloudPlaceholderIsNotCopied() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let package = try makePackage(marker: "placeholder", in: root.url.appendingPathComponent("ubiquity"))
        let transfer = ScriptedUbiquitousTransfer(state: .notDownloaded, becomeCurrentOnDownload: false)
        let cache = root.url.appendingPathComponent("cache", isDirectory: true)
        await #expect(throws: CompiledCoreMLModelStoreError.notDownloaded) {
            try await localCompiledCoreMLModelURL(
                from: .iCloudDrive(package),
                cacheRoot: cache,
                ubiquitous: transfer,
                downloadWait: UbiquitousDownloadWait(attempts: 2, sleepNanoseconds: 0)
            )
        }
        #expect(transfer.copyCount == 0)
        #expect(!FileManager.default.fileExists(atPath: cache.path))
    }

    @Test func iCloudRejectsAnUncompiledPackage() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let source = root.url.appendingPathComponent("Panel.mlpackage", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let transfer = ScriptedUbiquitousTransfer(state: .current)
        await #expect(throws: CompiledCoreMLModelStoreError.notCompiledPayload) {
            try await localCompiledCoreMLModelURL(
                from: .iCloudDrive(source),
                cacheRoot: root.url.appendingPathComponent("cache"),
                ubiquitous: transfer
            )
        }
        #expect(transfer.copyCount == 0)
    }

    @Test func ubiquitousReadinessCopiesOnlyTheCurrentStatus() {
        #expect(ubiquitousPackageReadiness(status: .current) == .current)
        #expect(ubiquitousPackageReadiness(status: .downloaded) == .needsDownload)
        #expect(ubiquitousPackageReadiness(status: .notDownloaded) == .needsDownload)
        #expect(ubiquitousPackageReadiness(status: nil) == .needsDownload)
    }

    @Test func cloudKitArchiveExpandsOutsideTheAssetURL() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let package = try makePackage(marker: "ck", in: root.url)
        let cloudKit = InMemoryCloudKitModels()
        try await publishCompiledModelPackage(at: package, recordName: "panel", cloudKit: cloudKit)
        let assetURL = try #require(cloudKit.archives["panel"])
        let cache = root.url.appendingPathComponent("cache", isDirectory: true)
        let local = try await localCompiledCoreMLModelURL(
            from: .cloudKit(recordName: "panel"),
            cacheRoot: cache,
            cloudKit: cloudKit
        )
        #expect(local.pathExtension == "mlmodelc")
        #expect(local.path.hasPrefix(cache.path))
        #expect(local != assetURL)
        let marker = try String(contentsOf: local.appendingPathComponent("marker.txt"), encoding: .utf8)
        #expect(marker == "ck")
    }

    @Test func archiveRoundTripPreservesThePackage() throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let package = try makePackage(marker: "round", in: root.url)
        let archive = try archiveCompiledModelPackage(at: package)
        defer { try? FileManager.default.removeItem(at: archive) }
        let expanded = try expandCompiledModelZip(Data(contentsOf: archive), into: root.url.appendingPathComponent("out"))
        let marker = try String(contentsOf: expanded.appendingPathComponent("marker.txt"), encoding: .utf8)
        #expect(marker == "round")
        #expect(expanded.pathExtension == "mlmodelc")
    }

    #if !os(watchOS)
    @Test func httpsZipLoadsThroughLoadCoreMLModel() async throws {
        let root = try TemporaryDirectory()
        defer { root.cleanup() }
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/CoreML/Identity.mlmodel")
        let compiled = try MLModel.compileModel(at: source)
        defer { try? FileManager.default.removeItem(at: compiled) }
        let archive = try archiveCompiledModelPackage(at: compiled)
        defer { try? FileManager.default.removeItem(at: archive) }
        let client = ScriptedHTTPClient(responses: [
            CompiledModelHTTPResponse(statusCode: 200, eTag: "\"id\"", body: Data(contentsOf: archive)),
        ])
        let local = try await localCompiledCoreMLModelURL(
            from: .https(URL(string: "https://example.com/Identity.mlmodelc.zip")!),
            cacheRoot: root.url,
            httpClient: client
        )
        let model = try loadCoreMLModel(at: local)
        #expect(model.configuration.computeUnits == .all)
        #expect(local.pathExtension == "mlmodelc")
    }
    #endif
}

private final class ScriptedHTTPClient: CompiledModelHTTPClient, @unchecked Sendable {
    var responses: [CompiledModelHTTPResponse]
    var failAfter: Int?
    private(set) var requests: [URLRequest] = []
    private let lock = NSLock()

    init(responses: [CompiledModelHTTPResponse]) {
        self.responses = responses
    }

    func perform(_ request: URLRequest) async throws -> CompiledModelHTTPResponse {
        lock.lock()
        defer { lock.unlock() }
        requests.append(request)
        if let failAfter, requests.count > failAfter {
            throw URLError(.networkConnectionLost)
        }
        guard !responses.isEmpty else {
            throw URLError(.networkConnectionLost)
        }
        return responses.removeFirst()
    }
}

private final class ScriptedUbiquitousTransfer: UbiquitousItemTransferring, @unchecked Sendable {
    var state: UbiquitousItemState
    var becomeCurrentOnDownload: Bool
    private(set) var downloadCount = 0
    private(set) var copyCount = 0
    private let lock = NSLock()

    init(state: UbiquitousItemState, becomeCurrentOnDownload: Bool = false) {
        self.state = state
        self.becomeCurrentOnDownload = becomeCurrentOnDownload
    }

    func state(of item: URL) -> UbiquitousItemState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    func startDownload(of item: URL) throws {
        lock.lock()
        defer { lock.unlock() }
        downloadCount += 1
        if becomeCurrentOnDownload {
            state = .current
        }
    }

    func copyItem(at source: URL, to destination: URL) throws {
        lock.lock()
        copyCount += 1
        lock.unlock()
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
    }
}

private final class InMemoryCloudKitModels: CompiledModelCloudKitClient, @unchecked Sendable {
    var archives: [String: URL] = [:]
    private let lock = NSLock()

    func downloadArchive(named recordName: String) async throws -> URL {
        lock.lock()
        defer { lock.unlock() }
        guard let url = archives[recordName] else {
            throw CompiledCoreMLModelStoreError.unavailable
        }
        return url
    }

    func uploadArchive(_ fileURL: URL, named recordName: String) async throws {
        lock.lock()
        defer { lock.unlock() }
        let stored = FileManager.default.temporaryDirectory
            .appendingPathComponent("slf-813-ck-\(UUID().uuidString).zip")
        try FileManager.default.copyItem(at: fileURL, to: stored)
        archives[recordName] = stored
    }
}

private struct TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("slf-813-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: url)
    }
}

private func makePackage(marker: String, in directory: URL) throws -> URL {
    let package = directory.appendingPathComponent("Panel.mlmodelc", isDirectory: true)
    try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
    try Data(marker.utf8).write(to: package.appendingPathComponent("marker.txt"))
    return package
}

private func storeZip(_ files: [(String, Data)]) -> Data {
    zipEntries(files.map { name, data in
        (name, data, UInt16(0), data)
    })
}

private func deflateZip(name: String, compressed: Data, uncompressed: Data) -> Data {
    zipEntries([(name, uncompressed, 8, compressed)])
}

private func zipEntries(_ files: [(String, Data, UInt16, Data)]) -> Data {
    var locals = Data()
    var central = Data()
    var offset: UInt32 = 0
    for (name, uncompressed, method, stored) in files {
        let nameData = Data(name.utf8)
        let crc = zipCRC32(uncompressed)
        var local = Data()
        local.append(zipLE32(0x04034b50))
        local.append(zipLE16(20))
        local.append(zipLE16(0))
        local.append(zipLE16(method))
        local.append(zipLE16(0))
        local.append(zipLE16(0))
        local.append(zipLE32(crc))
        local.append(zipLE32(UInt32(stored.count)))
        local.append(zipLE32(UInt32(uncompressed.count)))
        local.append(zipLE16(UInt16(nameData.count)))
        local.append(zipLE16(0))
        local.append(nameData)
        local.append(stored)

        var header = Data()
        header.append(zipLE32(0x02014b50))
        header.append(zipLE16(20))
        header.append(zipLE16(20))
        header.append(zipLE16(0))
        header.append(zipLE16(method))
        header.append(zipLE16(0))
        header.append(zipLE16(0))
        header.append(zipLE32(crc))
        header.append(zipLE32(UInt32(stored.count)))
        header.append(zipLE32(UInt32(uncompressed.count)))
        header.append(zipLE16(UInt16(nameData.count)))
        header.append(zipLE16(0))
        header.append(zipLE16(0))
        header.append(zipLE16(0))
        header.append(zipLE16(0))
        header.append(zipLE32(0))
        header.append(zipLE32(offset))
        header.append(nameData)
        offset += UInt32(local.count)
        locals.append(local)
        central.append(header)
    }
    var end = Data()
    end.append(zipLE32(0x06054b50))
    end.append(zipLE16(0))
    end.append(zipLE16(0))
    end.append(zipLE16(UInt16(files.count)))
    end.append(zipLE16(UInt16(files.count)))
    end.append(zipLE32(UInt32(central.count)))
    end.append(zipLE32(offset))
    end.append(zipLE16(0))
    locals.append(central)
    locals.append(end)
    return locals
}

private func zipLE16(_ value: UInt16) -> Data {
    Data([UInt8(value & 0xff), UInt8(value >> 8)])
}

private func zipLE32(_ value: UInt32) -> Data {
    var number = value
    return Data(Data(bytes: &number, count: 4))
}

private func zipCRC32(_ data: Data) -> UInt32 {
    var crc: UInt32 = 0xffff_ffff
    for byte in data {
        crc ^= UInt32(byte)
        for _ in 0..<8 {
            let mask = (crc & 1) == 1 ? UInt32(0xedb8_8320) : 0
            crc = (crc >> 1) ^ mask
        }
    }
    return ~crc
}
