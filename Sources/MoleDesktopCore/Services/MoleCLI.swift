import Foundation
import Darwin

public struct CLIExecutionResult: Sendable, Equatable {
    public let executablePath: String
    public let arguments: [String]
    public let stdout: String
    public let stderr: String
    public let exitCode: Int32
    public let durationSeconds: TimeInterval

    public init(
        executablePath: String,
        arguments: [String],
        stdout: String,
        stderr: String,
        exitCode: Int32,
        durationSeconds: TimeInterval
    ) {
        self.executablePath = executablePath
        self.arguments = arguments
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
        self.durationSeconds = durationSeconds
    }

    public var combinedOutput: String {
        if stderr.isEmpty { return stdout }
        if stdout.isEmpty { return stderr }
        return stdout + "\n" + stderr
    }
}

public enum MoleCLIError: LocalizedError, Sendable, Equatable {
    case binaryNotFound
    case executionFailed(exitCode: Int32, message: String)
    case timedOut(seconds: TimeInterval)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "Mole CLI (`mo`) not found. Install it with `brew install mole`."
        case .executionFailed(let code, let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "Mole CLI exited with code \(code)."
            }
            return "Mole CLI exited with code \(code): \(trimmed)"
        case .timedOut(let seconds):
            return "Mole CLI command timed out after \(Int(seconds))s."
        case .cancelled:
            return "Operation cancelled."
        }
    }
}

public final class MoleCLI: Sendable {
    public static let shared = MoleCLI()

    private let candidatePaths: [String]
    private let allowPATHFallback: Bool
    private let environmentOverrides: [String: String]

    public init(
        candidatePaths: [String] = [
            "/opt/homebrew/bin/mo",
            "/usr/local/bin/mo",
            "/opt/homebrew/bin/mole",
            "/usr/local/bin/mole"
        ],
        allowPATHFallback: Bool = true,
        environmentOverrides: [String: String] = [:]
    ) {
        self.candidatePaths = candidatePaths
        self.allowPATHFallback = allowPATHFallback
        self.environmentOverrides = environmentOverrides
    }

    public func locateBinary() -> String? {
        let fm = FileManager.default
        for path in candidatePaths where fm.isExecutableFile(atPath: path) {
            return path
        }
        guard allowPATHFallback else { return nil }
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let moPath = String(dir) + "/mo"
                if fm.isExecutableFile(atPath: moPath) {
                    return moPath
                }
                let molePath = String(dir) + "/mole"
                if fm.isExecutableFile(atPath: molePath) {
                    return molePath
                }
            }
        }
        return nil
    }

    public func defaultEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let prefix = "/opt/homebrew/bin:/usr/local/bin"
        if !existingPath.contains("/opt/homebrew/bin") {
            env["PATH"] = "\(prefix):\(existingPath)"
        }
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        env["CI"] = "1"
        for (key, value) in environmentOverrides {
            env[key] = value
        }
        return env
    }

    /// Executes `mo` with structured cancellation, timeout, and strict non-zero exit blocking (`R3-06`).
    /// Unless `allowNonZeroExit` is explicitly `true`, any non-zero process termination status throws
    /// `MoleCLIError.executionFailed(exitCode:message:)` so failed CLI invocations never enter success paths.
    public func run(
        arguments: [String],
        timeout: TimeInterval = 180,
        allowNonZeroExit: Bool = false,
        onLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> CLIExecutionResult {
        guard let binary = locateBinary() else {
            throw MoleCLIError.binaryNotFound
        }

        let env = defaultEnvironment()
        let start = Date()
        let holder = ProcessHolder()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: binary)
                process.arguments = arguments
                process.environment = env
                process.standardInput = FileHandle.nullDevice

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let stateBox = ProcessRunState(
                    stdoutPipe: stdoutPipe,
                    stderrPipe: stderrPipe,
                    continuation: continuation,
                    onLine: onLine
                )

                stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    guard !data.isEmpty else {
                        handle.readabilityHandler = nil
                        return
                    }
                    stateBox.appendStdout(data)
                }

                stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    guard !data.isEmpty else {
                        handle.readabilityHandler = nil
                        return
                    }
                    stateBox.appendStderr(data)
                }

                process.terminationHandler = { proc in
                    holder.markTerminated()
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil

                    let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    let (outStr, errStr) = stateBox.drain(remainingOut: remainingOut, remainingErr: remainingErr)

                    let result = CLIExecutionResult(
                        executablePath: binary,
                        arguments: arguments,
                        stdout: outStr,
                        stderr: errStr,
                        exitCode: proc.terminationStatus,
                        durationSeconds: Date().timeIntervalSince(start)
                    )
                    if proc.terminationStatus != 0 && !allowNonZeroExit {
                        stateBox.finish(
                            .failure(
                                MoleCLIError.executionFailed(
                                    exitCode: proc.terminationStatus,
                                    message: result.combinedOutput
                                )
                            )
                        )
                    } else {
                        stateBox.finish(.success(result))
                    }
                }

                if holder.isAlreadyCancelled {
                    holder.markTerminated()
                    stateBox.finish(.failure(MoleCLIError.cancelled))
                    return
                }

                do {
                    try process.run()
                } catch {
                    holder.markTerminated()
                    stateBox.finish(.failure(error))
                    return
                }

                if !holder.registerLaunched(process: process, stateBox: stateBox) {
                    holder.markTerminated()
                    holder.terminateProcessImmediately(process)
                    stateBox.finish(.failure(MoleCLIError.cancelled))
                    return
                }

                holder.scheduleTimeout(seconds: timeout)
            }
        } onCancel: {
            holder.cancel()
        }
    }

    public func inspectEnvironment() async -> MoleEnvironmentInfo {
        guard let path = locateBinary() else {
            return MoleEnvironmentInfo(isAvailable: false)
        }
        do {
            let res = try await run(arguments: ["--version"], timeout: 15, allowNonZeroExit: false)
            return MoleOutputParser.parseVersionOutput(res.stdout, cliPath: path)
        } catch {
            return MoleEnvironmentInfo(
                cliPath: path,
                version: "Error",
                isAvailable: false,
                rawVersionOutput: error.localizedDescription
            )
        }
    }
}

private final class ProcessHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var stateBox: ProcessRunState?
    private var timeoutWork: DispatchWorkItem?
    private var launchedPID: pid_t = 0
    private var isCancelled = false
    private var hasTerminated = false

    var isAlreadyCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isCancelled
    }

    func registerLaunched(
        process: Process,
        stateBox: ProcessRunState
    ) -> Bool {
        lock.lock()
        if isCancelled {
            launchedPID = process.processIdentifier
            lock.unlock()
            return false
        }
        if !hasTerminated {
            self.process = process
            self.stateBox = stateBox
            self.launchedPID = process.processIdentifier
        }
        lock.unlock()
        return true
    }

    func scheduleTimeout(seconds: TimeInterval) {
        let work = DispatchWorkItem { [weak self] in
            self?.timeout(seconds: seconds)
        }
        lock.lock()
        if isCancelled || hasTerminated {
            lock.unlock()
            work.cancel()
            return
        }
        timeoutWork?.cancel()
        timeoutWork = work
        lock.unlock()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func markTerminated() {
        lock.lock()
        hasTerminated = true
        let work = timeoutWork
        process = nil
        stateBox = nil
        timeoutWork = nil
        lock.unlock()
        work?.cancel()
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let proc = process
        let box = stateBox
        let work = timeoutWork
        let alreadyDone = hasTerminated
        if !alreadyDone {
            process = nil
            stateBox = nil
            timeoutWork = nil
        }
        lock.unlock()

        guard !alreadyDone else { return }
        work?.cancel()
        if let proc {
            terminateProcessImmediately(proc)
        }
        box?.finish(.failure(MoleCLIError.cancelled))
    }

    func timeout(seconds: TimeInterval) {
        lock.lock()
        let proc = process
        let box = stateBox
        let alreadyDone = hasTerminated
        if !alreadyDone {
            process = nil
            stateBox = nil
            timeoutWork = nil
        }
        lock.unlock()

        guard !alreadyDone else { return }
        if let proc {
            terminateProcessImmediately(proc)
        }
        box?.finish(.failure(MoleCLIError.timedOut(seconds: seconds)))
    }

    func terminateProcessImmediately(_ proc: Process) {
        guard proc.isRunning else { return }
        let pid = proc.processIdentifier
        proc.terminate()
        if pid > 0 {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
                self.escalateKillIfStillRunning(pid: pid)
            }
        }
    }

    private func escalateKillIfStillRunning(pid: pid_t) {
        lock.lock()
        let shouldKill = !hasTerminated && launchedPID == pid
        lock.unlock()
        if shouldKill {
            _ = Darwin.kill(pid, SIGKILL)
        }
    }
}

private final class ProcessRunState: @unchecked Sendable {
    private let lock = NSLock()
    private var stdoutChunks = Data()
    private var stderrChunks = Data()
    private var lineBuffer = ""
    private var didResume = false
    private let stdoutPipe: Pipe
    private let stderrPipe: Pipe
    private let continuation: CheckedContinuation<CLIExecutionResult, Error>
    private let onLine: (@Sendable (String) -> Void)?

    init(
        stdoutPipe: Pipe,
        stderrPipe: Pipe,
        continuation: CheckedContinuation<CLIExecutionResult, Error>,
        onLine: (@Sendable (String) -> Void)?
    ) {
        self.stdoutPipe = stdoutPipe
        self.stderrPipe = stderrPipe
        self.continuation = continuation
        self.onLine = onLine
    }

    func appendStdout(_ data: Data) {
        var emitted: [String] = []
        lock.lock()
        stdoutChunks.append(data)
        if let chunk = String(data: data, encoding: .utf8), onLine != nil {
            lineBuffer.append(chunk)
            let lines = lineBuffer.components(separatedBy: .newlines)
            if lines.count > 1 {
                for line in lines.dropLast() {
                    let clean = MoleOutputParser.stripANSI(line)
                    if !clean.trimmingCharacters(in: .whitespaces).isEmpty {
                        emitted.append(clean)
                    }
                }
                lineBuffer = lines.last ?? ""
            }
        }
        lock.unlock()
        if let onLine {
            for line in emitted { onLine(line) }
        }
    }

    func appendStderr(_ data: Data) {
        lock.lock()
        stderrChunks.append(data)
        lock.unlock()
    }

    func drain(remainingOut: Data, remainingErr: Data) -> (String, String) {
        var tailLine: String?
        lock.lock()
        if !remainingOut.isEmpty { stdoutChunks.append(remainingOut) }
        if !remainingErr.isEmpty { stderrChunks.append(remainingErr) }
        if !lineBuffer.isEmpty, onLine != nil {
            let clean = MoleOutputParser.stripANSI(lineBuffer)
            if !clean.trimmingCharacters(in: .whitespaces).isEmpty {
                tailLine = clean
            }
            lineBuffer = ""
        }
        let outStr = String(data: stdoutChunks, encoding: .utf8) ?? ""
        let errStr = String(data: stderrChunks, encoding: .utf8) ?? ""
        lock.unlock()
        if let tailLine, let onLine {
            onLine(tailLine)
        }
        return (outStr, errStr)
    }

    func finish(_ result: Result<CLIExecutionResult, Error>) {
        lock.lock()
        guard !didResume else {
            lock.unlock()
            return
        }
        didResume = true
        lock.unlock()
        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil
        continuation.resume(with: result)
    }
}
