import Foundation

public final class SystemStatusService: Sendable {
    private let cli: MoleCLI
    private let nativeMetrics = NativeSystemMetrics()

    public init(cli: MoleCLI = .shared) {
        self.cli = cli
    }

    public func instantNativeSnapshot() -> StatusSnapshot {
        nativeMetrics.captureSnapshot()
    }

    public func fetchSnapshot() async -> StatusSnapshot {
        if cli.locateBinary() != nil {
            do {
                let res = try await cli.run(arguments: ["status", "--json"], timeout: 15)
                if res.exitCode == 0 {
                    return try MoleOutputParser.parseStatusJSON(res.stdout)
                }
            } catch {
                // Fall back seamlessly to native Mach/sysctl metrics
            }
        }
        return nativeMetrics.captureSnapshot()
    }
}
