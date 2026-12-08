#if canImport(Darwin)
    import Dispatch
    import Foundation

    /// Reports changes to one file, following the path when the file is replaced.
    ///
    /// Use from the main thread; `onChange` is called there.
    ///
    /// - Every event is handled as it arrives, so a rename or delete is never hidden by a later
    ///   write: callers may coalesce `onChange`, but re-opening does not depend on that.
    /// - The cancel handler owns the descriptor value, so it is closed even when this object
    ///   is already gone by the time the handler runs.
    public final class FileEventSource {
        private let path: String
        private let onChange: () -> Void
        private var source: DispatchSourceFileSystemObject?
        private var stopped = false

        /// Time for an atomic save (remove + rename) to put the new file in place.
        private static let reopenDelay = 0.15
        /// How often to look for the file again while it is missing (mid-rotation).
        private static let retryDelay = 0.5

        public init(path: String, onChange: @escaping () -> Void) {
            self.path = path
            self.onChange = onChange
            openSource(replaced: false)
        }

        deinit { source?.cancel() }

        public func stop() {
            stopped = true
            source?.cancel()
            source = nil
        }

        private func openSource(replaced: Bool) {
            guard !stopped else { return }
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else {
                reopen(after: Self.retryDelay)
                return
            }
            let src = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete], queue: .main)
            src.setEventHandler { [weak self] in self?.handleEvent() }
            src.setCancelHandler { close(fd) }
            src.resume()
            source = src
            // Writes made while no source was attached produced no event.
            if replaced { onChange() }
        }

        private func handleEvent() {
            guard let src = source else { return }
            let events = src.data
            if events.contains(.rename) || events.contains(.delete) {
                // The path now names a different file (or nothing yet): follow it.
                src.cancel()
                source = nil
                reopen(after: Self.reopenDelay)
            }
            onChange()
        }

        private func reopen(after delay: Double) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.openSource(replaced: true)
            }
        }
    }
#endif
