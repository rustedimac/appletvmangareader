import Foundation

/// Waits for work for a limited time.
public enum Deadline {
    /// The result of `work`, or nil when it hasn't finished within
    /// `timeout`. On a timeout the work is cancelled, but this returns
    /// right away even if the work ignores cancellation (a network call
    /// stuck in a client that doesn't check for it), so a caller is never
    /// held past `timeout`. Cancelling the caller cancels the work and
    /// returns nil.
    public static func race<T: Sendable>(_ timeout: Duration,
                                         _ work: @escaping @Sendable () async -> T) async -> T? {
        let worker = Task { await work() }
        let box = ResumeOnce<T?>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
                box.set(continuation)
                let timer = Task {
                    try? await Task.sleep(for: timeout)
                    guard !Task.isCancelled else { return }
                    box.resume(nil)
                    worker.cancel()
                }
                Task {
                    let value = await worker.value
                    timer.cancel()
                    box.resume(value)
                }
            }
        } onCancel: {
            worker.cancel()
            box.resume(nil)
        }
    }

    /// Waits for `work` at most `timeout`; past that, the work carries on
    /// in the background (not cancelled) and this returns. For steps whose
    /// result isn't needed but which shouldn't be cut off halfway, such as
    /// sending queued reading progress.
    public static func waitAtMost(_ timeout: Duration, _ work: @escaping @Sendable () async -> Void) async {
        let worker = Task { await work() }
        let box = ResumeOnce<Void>()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            box.set(continuation)
            let timer = Task {
                try? await Task.sleep(for: timeout)
                box.resume(())
            }
            Task {
                await worker.value
                timer.cancel()
                box.resume(())
            }
        }
    }
}

/// Resumes a continuation once, whichever side gets there first. A resume
/// that arrives before the continuation is set is kept for it.
private final class ResumeOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?
    private var pending: T?
    private var done = false

    func set(_ continuation: CheckedContinuation<T, Never>) {
        lock.lock()
        if done, let value = pending {
            pending = nil
            lock.unlock()
            continuation.resume(returning: value)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func resume(_ value: T) {
        lock.lock()
        guard !done else { lock.unlock(); return }
        done = true
        if let continuation {
            self.continuation = nil
            lock.unlock()
            continuation.resume(returning: value)
        } else {
            pending = value
            lock.unlock()
        }
    }
}
