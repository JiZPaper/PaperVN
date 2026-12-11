import Foundation
#if os(iOS) || os(visionOS)
import UIKit
#endif

/// 只有资料库同步任务及其子任务使用这套重试策略。
nonisolated enum 资料库同步请求 {
    @TaskLocal static var 同步中 = false

    @MainActor static func 任务(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        Task { await 执行(operation) }
    }

    @MainActor static func 执行(_ operation: @MainActor () async -> Void) async {
        #if os(iOS) || os(visionOS)
        let background = 后台任务()
        background.开始()
        defer { background.结束() }
        #endif
        await $同步中.withValue(true, operation: operation)
    }

    static func 发送<R: URLResponse>(
        允许: Bool = true,
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> (Data, R)
    ) async throws -> (Data, R) {
        guard 同步中, 允许 else { return try await operation() }
        return try await 重试 {
            let result = try await operation()
            if let http = result.1 as? HTTPURLResponse, [408, 504].contains(http.statusCode) {
                throw URLError(.timedOut)
            }
            return result
        }
    }

    /// 在原来的请求位置重试，因此已经读完的页和已经写入的条目不用重做。
    static func 重试<T>(
        允许: Bool = true,
        常规退避: [Duration] = [],
        也可重试: (Error) -> Bool = { _ in false },
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> T
    ) async throws -> T {
        let delays = 同步中 ? [.seconds(1), .seconds(2), .seconds(4)] : 常规退避
        guard 允许, !delays.isEmpty else { return try await operation() }
        var retries = 0
        while true {
            try Task.checkCancellation()
            do {
                return try await operation()
            } catch where 是临时网络错误(error) || 也可重试(error) {
                try Task.checkCancellation()
                let wasBackgrounded = try await 等待前台()
                if !wasBackgrounded {
                    guard retries < delays.count else { throw error }
                    try await Task.sleep(for: delays[retries])
                    retries += 1
                    _ = try await 等待前台()
                }
            }
        }
    }

    private static func 是临时网络错误(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        switch error.code {
        case .timedOut, .networkConnectionLost, .notConnectedToInternet,
             .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed: return true
        case .cancelled: return 同步中 && !Task.isCancelled
        default: return false
        }
    }

    /// 后台运行时间有限。连接在后台中断时保留进度，回到前台后再用同一个请求继续。
    @MainActor private static func 等待前台() async throws -> Bool {
        #if os(iOS) || os(visionOS)
        guard 同步中, UIApplication.shared.applicationState == .background else { return false }
        let notifications = NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification)
        for await _ in notifications { break }
        try Task.checkCancellation()
        return true
        #else
        return false
        #endif
    }

    #if os(iOS) || os(visionOS)
    @MainActor private final class 后台任务 {
        private var id = UIBackgroundTaskIdentifier.invalid

        func 开始() {
            id = UIApplication.shared.beginBackgroundTask(withName: "资料库同步") { self.结束() }
        }

        func 结束() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
    }
    #endif
}
