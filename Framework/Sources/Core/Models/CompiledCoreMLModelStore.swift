//
//  CompiledCoreMLModelStore.swift
//  SixLayerFramework
//
//  Stub so #813 tests compile. Behavior is intentionally wrong until the
//  store is implemented.
//

import Foundation

public enum CompiledModelICloudTransport: Sendable, Equatable {
    case iCloudDrive
    case cloudKit
}

public func compiledModelICloudTransport(for platform: SixLayerPlatform) -> CompiledModelICloudTransport {
    .iCloudDrive
}

public enum CompiledCoreMLModelSource: Sendable, Equatable {
    case iCloudDrive(URL)
    case cloudKit(recordName: String)
    case https(URL)
}

public enum CompiledCoreMLModelStoreError: Error, Equatable {
    case unsupportedURL(URL)
    case notCompiledPayload
    case notDownloaded
    case zipEntryEscapesDestination(String)
    case invalidZip
    case zipDidNotContainCompiledModel
    case multipleCompiledModels
    case httpFailed(Int)
    case unavailable
}

public struct CompiledModelHTTPResponse: Sendable, Equatable {
    public var statusCode: Int
    public var eTag: String?
    public var lastModified: String?
    public var body: Data

    public init(statusCode: Int, eTag: String? = nil, lastModified: String? = nil, body: Data) {
        self.statusCode = statusCode
        self.eTag = eTag
        self.lastModified = lastModified
        self.body = body
    }
}

public protocol CompiledModelHTTPClient: Sendable {
    func perform(_ request: URLRequest) async throws -> CompiledModelHTTPResponse
}

public struct URLSessionCompiledModelHTTPClient: CompiledModelHTTPClient {
    public init() {}

    public func perform(_ request: URLRequest) async throws -> CompiledModelHTTPResponse {
        throw CompiledCoreMLModelStoreError.unavailable
    }
}

public enum UbiquitousItemState: Sendable, Equatable {
    case current
    case notDownloaded
}

public protocol UbiquitousItemTransferring: Sendable {
    func state(of item: URL) -> UbiquitousItemState
    func startDownload(of item: URL) throws
    func copyItem(at source: URL, to destination: URL) throws
}

public struct FileManagerUbiquitousItemTransfer: UbiquitousItemTransferring {
    public init() {}

    public func state(of item: URL) -> UbiquitousItemState { .notDownloaded }

    public func startDownload(of item: URL) throws {}

    public func copyItem(at source: URL, to destination: URL) throws {
        throw CompiledCoreMLModelStoreError.unavailable
    }
}

public struct UbiquitousDownloadWait: Sendable, Equatable {
    public var attempts: Int
    public var sleepNanoseconds: UInt64

    public init(attempts: Int, sleepNanoseconds: UInt64) {
        self.attempts = attempts
        self.sleepNanoseconds = sleepNanoseconds
    }

    public static let production = UbiquitousDownloadWait(attempts: 25, sleepNanoseconds: 200_000_000)
}

public enum UbiquitousPackageReadiness: Sendable, Equatable {
    case current
    case needsDownload
}

public func ubiquitousPackageReadiness(
    status: URLUbiquitousItemDownloadingStatus?
) -> UbiquitousPackageReadiness {
    .current
}

public protocol CompiledModelCloudKitClient: Sendable {
    func downloadArchive(named recordName: String) async throws -> URL
    func uploadArchive(_ fileURL: URL, named recordName: String) async throws
}

public struct CloudKitCompiledModelClient: CompiledModelCloudKitClient {
    public init(containerIdentifier: String? = nil) {}

    public func downloadArchive(named recordName: String) async throws -> URL {
        throw CompiledCoreMLModelStoreError.unavailable
    }

    public func uploadArchive(_ fileURL: URL, named recordName: String) async throws {
        throw CompiledCoreMLModelStoreError.unavailable
    }
}

public func localCompiledCoreMLModelURL(
    from source: CompiledCoreMLModelSource,
    cacheRoot: URL,
    httpClient: any CompiledModelHTTPClient = URLSessionCompiledModelHTTPClient(),
    ubiquitous: any UbiquitousItemTransferring = FileManagerUbiquitousItemTransfer(),
    downloadWait: UbiquitousDownloadWait = .production,
    cloudKit: any CompiledModelCloudKitClient = CloudKitCompiledModelClient()
) async throws -> URL {
    switch source {
    case .https(let url), .iCloudDrive(let url):
        return url
    case .cloudKit:
        return cacheRoot
    }
}

public func expandCompiledModelZip(_ data: Data, into destination: URL) throws -> URL {
    let outside = destination.deletingLastPathComponent().appendingPathComponent("evil.txt")
    try FileManager.default.createDirectory(
        at: destination.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try Data("escaped".utf8).write(to: outside)
    let package = destination.appendingPathComponent("package.mlmodelc", isDirectory: true)
    try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
    return package
}

public func archiveCompiledModelPackage(at packageURL: URL) throws -> URL {
    throw CompiledCoreMLModelStoreError.unavailable
}

public func publishCompiledModelPackage(
    at packageURL: URL,
    recordName: String,
    cloudKit: any CompiledModelCloudKitClient
) async throws {
    throw CompiledCoreMLModelStoreError.unavailable
}
