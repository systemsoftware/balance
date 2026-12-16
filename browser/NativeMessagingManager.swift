#if os(macOS)
import Darwin
import Foundation
import OSLog
import WebKit

/// Bridges WebKit's native messaging APIs to Chromium stdio hosts.
@MainActor
final class NativeMessagingManager {
    private struct Manifest: Decodable {
        let name: String
        let path: String
        let type: String
        let allowed_origins: [String]
    }

    private struct Session {
        let context: WKWebExtensionContext
        let host: HostProcess
        let port: WKWebExtension.MessagePort?
        let reply: ((Any?, Error?) -> Void)?
    }

    private enum Failure: LocalizedError {
        case invalidHostName, unverifiedExtension, hostNotFound, invalidManifest, notAllowed
        case invalidFrame, disconnected, timedOut, busy

        var errorDescription: String? {
            switch self {
            case .invalidHostName: return "The native messaging host name is invalid."
            case .unverifiedExtension: return "Native messaging requires a verified Chrome Web Store installation."
            case .hostNotFound: return "The native messaging host manifest could not be found or accessed."
            case .invalidManifest: return "The native messaging host manifest or executable is invalid or inaccessible."
            case .notAllowed: return "This extension is not authorized to use the native messaging host."
            case .invalidFrame: return "The native messaging host exchanged an invalid or oversized JSON message."
            case .disconnected: return "The native messaging host disconnected before replying."
            case .timedOut: return "The native messaging host did not reply in time."
            case .busy: return "The native messaging connection limit has been reached."
            }
        }
    }

    private let logger = Logger(subsystem: "com.systemsoftware.balance", category: "NativeMessaging")
    private var sessions: [UUID: Session] = [:]

    func send(_ message: Any, to name: String?, from context: WKWebExtensionContext,
              chromeID: String?, reply: @escaping (Any?, Error?) -> Void) {
        do {
            let frame = try HostProcess.frame(for: message)
            let id = try start(name, context: context, chromeID: chromeID, port: nil, reply: reply)
            enqueue(frame, for: id)
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
                self?.finish(id, error: Failure.timedOut)
            }
        } catch {
            logFailure(error)
            reply(nil, error)
        }
    }

    func connect(_ port: WKWebExtension.MessagePort, from context: WKWebExtensionContext,
                 chromeID: String?, completion: @escaping (Error?) -> Void) {
        do {
            let id = try start(port.applicationIdentifier, context: context, chromeID: chromeID,
                               port: port, reply: nil)
            port.messageHandler = { [weak self] message, error in
                guard let self else { return }
                do {
                    if let error { throw error }
                    let frame = try HostProcess.frame(for: message ?? NSNull())
                    self.enqueue(frame, for: id)
                } catch {
                    self.finish(id, error: error)
                }
            }
            port.disconnectHandler = { [weak self] _ in self?.finish(id) }
            completion(nil)
        } catch {
            logFailure(error)
            completion(error)
        }
    }

    func disconnect(context: WKWebExtensionContext) {
        let ids = sessions.keys.filter { sessions[$0]?.context === context }
        for id in ids {
            finish(id, error: Failure.disconnected)
        }
    }

    private func start(_ name: String?, context: WKWebExtensionContext, chromeID: String?,
                       port: WKWebExtension.MessagePort?, reply: ((Any?, Error?) -> Void)?) throws -> UUID {
        logger.notice("WebKit requested native messaging (persistent port: \(port != nil))")
        guard sessions.count < 32 else { throw Failure.busy }
        guard let name, name.range(of: #"\A[a-z0-9_]+(\.[a-z0-9_]+)*\z"#, options: .regularExpression) != nil,
              name.utf8.count <= 250 else { throw Failure.invalidHostName }
        guard let chromeID else { throw Failure.unverifiedExtension }
        guard context.hasPermission(.nativeMessaging) else { throw Failure.notAllowed }

        let origin = "chrome-extension://\(chromeID)/"
        let executable = try executable(for: name, origin: origin)
        logger.notice("Native messaging host manifest authorized the extension")
        let host = try HostProcess(executable: executable, origin: origin)
        logger.notice("Native messaging helper launched")
        let id = UUID()
        sessions[id] = Session(context: context, host: host, port: port, reply: reply)
        host.readMessages { [weak self] result in
            guard let self, let session = self.sessions[id] else { return false }
            switch result {
            case .success(let message?):
                if let port = session.port {
                    port.sendMessage(message, completionHandler: { [weak self] error in
                        if let error { self?.finish(id, error: error) }
                    })
                    return true
                }
                self.finish(id, message: message)
            case .success(nil):
                self.logger.notice("Native messaging helper closed its output stream")
                self.finish(id, error: session.reply == nil ? nil : Failure.disconnected)
            case .failure(let error):
                self.finish(id, error: error)
            }
            return false
        }
        return id
    }

    private func enqueue(_ frame: Data, for id: UUID) {
        guard let host = sessions[id]?.host else { return }
        guard host.pendingBytes + frame.count <= HostProcess.maxOutgoingBytes + 4 else {
            finish(id, error: Failure.busy)
            return
        }
        host.write(frame) { [weak self] error in
            if let error { self?.finish(id, error: error) }
        }
    }

    private func finish(_ id: UUID, message: Any? = nil, error: Error? = nil) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        if let error { logFailure(error) }
        session.host.stop()
        if let port = session.port {
            port.messageHandler = nil
            port.disconnectHandler = nil
            if !port.isDisconnected {
                port.disconnect(throwing: error)
            }
        }
        session.reply?(message, error)
    }

    private func logFailure(_ error: Error) {
        if let failure = error as? Failure, let description = failure.errorDescription {
            logger.error("\(description, privacy: .public)")
        } else {
            let systemError = error as NSError
            logger.error("Native messaging error \(systemError.domain, privacy: .public) (\(systemError.code))")
        }
    }

    private func executable(for name: String, origin: String) throws -> URL {
        let fileManager = FileManager.default
        var supportDirectories = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        if let home = NSHomeDirectoryForUser(NSUserName()) {
            let support = URL(fileURLWithPath: home, isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
            if !supportDirectories.contains(where: { $0.path == support.path }) {
                supportDirectories.append(support)
            }
        }
        let userBrowsers = ["Balance", "Google/Chrome", "Google/ChromeForTesting", "Chromium"]
        let systemBrowserPaths = [
            "/Library/Application Support/Balance",
            "/Library/Google/Chrome",
            "/Library/Google/ChromeForTesting",
            "/Library/Application Support/Chromium"
        ]
        let browserDirectories = supportDirectories.flatMap { support in
            userBrowsers.map { support.appendingPathComponent($0, isDirectory: true) }
        } + systemBrowserPaths.map { URL(fileURLWithPath: $0, isDirectory: true) }
        for browser in browserDirectories {
            let manifestURL = browser.appendingPathComponent("NativeMessagingHosts/\(name).json")
            let resolved = manifestURL.resolvingSymlinksInPath()
            let file: FileHandle
            do {
                guard try resolved.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw Failure.invalidManifest
                }
                file = try FileHandle(forReadingFrom: resolved)
            } catch CocoaError.fileReadNoSuchFile {
                continue
            } catch CocoaError.fileReadNoPermission {
                continue
            }
            defer { try? file.close() }

            let limit = 1024 * 1024
            guard let data = try file.read(upToCount: limit + 1), data.count <= limit,
                  let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
                  manifest.name == name, manifest.type == "stdio", manifest.path.hasPrefix("/"),
                  !manifest.path.contains("\0") else { throw Failure.invalidManifest }
            guard manifest.allowed_origins.contains(origin) else { throw Failure.notAllowed }
            let url = URL(fileURLWithPath: manifest.path)
            guard try url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
                  fileManager.isExecutableFile(atPath: url.path) else { throw Failure.invalidManifest }
            return url
        }
        throw Failure.hostNotFound
    }

    @MainActor
    private final class HostProcess {
        // Chrome limits host replies to 1 MiB and requests to the host to 64 MiB.
        static let maxOutgoingBytes = 64 * 1024 * 1024
        nonisolated private static let maxIncomingBytes = 1024 * 1024

        private let process = Process()
        private let input = Pipe()
        private let output = Pipe()
        private let writer = DispatchQueue(label: "Balance.nativeMessaging.writer", qos: .utility)
        private(set) var pendingBytes = 0

        init(executable: URL, origin: String) throws {
            process.executableURL = executable
            process.currentDirectoryURL = executable.deletingLastPathComponent()
            process.arguments = [origin]
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
                throw Failure.disconnected
            }
            try process.run()
        }

        static func frame(for message: Any) throws -> Data {
            let json = try JSONSerialization.data(withJSONObject: message, options: .fragmentsAllowed)
            guard json.count <= maxOutgoingBytes else { throw Failure.invalidFrame }
            var length = UInt32(json.count)
            var data = withUnsafeBytes(of: &length) { Data($0) }
            data.append(json)
            return data
        }

        func write(_ frame: Data, completion: @escaping (Error?) -> Void) {
            pendingBytes += frame.count
            let handle = input.fileHandleForWriting
            writer.async {
                let error: Error?
                do {
                    try handle.write(contentsOf: frame)
                    error = nil
                } catch let writeError {
                    error = writeError
                }
                DispatchQueue.main.async {
                    self.pendingBytes -= frame.count
                    completion(error)
                }
            }
        }

        func readMessages(_ receive: @escaping (Result<Any?, Error>) -> Bool) {
            let handle = output.fileHandleForReading
            DispatchQueue.global(qos: .utility).async {
                defer { try? handle.close() }
                do {
                    while let message = try Self.readMessage(from: handle) {
                        guard DispatchQueue.main.sync(execute: { receive(.success(message)) }) else { return }
                    }
                    DispatchQueue.main.async { _ = receive(.success(nil)) }
                } catch {
                    DispatchQueue.main.async { _ = receive(.failure(error)) }
                }
            }
        }

        nonisolated private static func readMessage(from handle: FileHandle) throws -> Any? {
            guard let header = try readExactly(4, from: handle) else { return nil }
            let length = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
            guard (1...maxIncomingBytes).contains(length),
                  let body = try readExactly(length, from: handle) else { throw Failure.invalidFrame }
            return try JSONSerialization.jsonObject(with: body, options: .fragmentsAllowed)
        }

        nonisolated private static func readExactly(_ length: Int, from handle: FileHandle) throws -> Data? {
            var data = Data()
            while data.count < length {
                guard let chunk = try handle.read(upToCount: length - data.count), !chunk.isEmpty else {
                    if data.isEmpty { return nil }
                    throw Failure.invalidFrame
                }
                data.append(chunk)
            }
            return data
        }

        func stop() {
            writer.async { [input] in try? input.fileHandleForWriting.close() }
            guard process.isRunning else { return }
            process.terminate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [process] in
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
    }
}
#endif
