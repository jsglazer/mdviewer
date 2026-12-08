import AppKit
import MarkdownRenderKit

/// Keeps a document window in step with its file on disk.
///
/// One mechanism for both jobs mdview needs:
/// - **Live reload / Tail Mode.** A kernel file-system event source on the file
///   (write, extend, rename, delete) fires within milliseconds of another process
///   writing, so a log being appended to several times a second is followed smoothly.
///   Editors that save by rename or delete-and-recreate (vim, atomic writes) replace
///   the inode, so the source is re-opened on the new file.
/// - **Never clobber edits.** The reload is the standard
///   `NSDocument.revert(toContentsOf:ofType:)`, and it only runs when the document has
///   no unsaved changes and the file on disk is newer than what the document last read
///   or wrote. A document with unsaved edits is never touched; saving it over an
///   outside change gets AppKit's "changed by another application" sheet.
///
/// The app becoming active also triggers a check, which catches anything the event
/// source missed (e.g. a file replaced while its folder was briefly unavailable).
final class DocumentFileMonitor {
    private weak var window: NSWindow?
    private var source: FileEventSource?
    private var pendingCheck: DispatchWorkItem?
    private var activationObserver: Any?
    private var stopped = false

    /// Coalesces the burst of events a single write produces (large writes arrive in
    /// chunks; an atomic save is a remove + rename pair).
    private static let settleDelay = 0.08

    init(url: URL, window: NSWindow) {
        self.window = window
        source = FileEventSource(path: url.path) { [weak self] in self?.scheduleCheck() }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck() }
        }
    }

    func stop() {
        stopped = true
        pendingCheck?.cancel()
        source?.stop()
        source = nil
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
    }

    deinit { stop() }

    // MARK: - Reload

    private func scheduleCheck() {
        pendingCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.readThenReload() }
        pendingCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay, execute: work)
    }

    /// Reads the file in the background first, so a slow disk, network share or cloud download
    /// is waited for there; the revert on the main thread then reads it from the system's cache.
    private func readThenReload() {
        guard let fileURL = cleanDocument?.fileURL else { return }
        Task { [weak self] in
            await Task.detached { _ = try? Data(contentsOf: fileURL) }.value
            self?.reloadIfCleanAndStale()
        }
    }

    /// The window's document, unless it has unsaved edits.
    private var cleanDocument: NSDocument? {
        guard !stopped, let window,
            let document = NSDocumentController.shared.document(for: window),
            !document.isDocumentEdited
        else { return nil }
        return document
    }

    private func reloadIfCleanAndStale() {
        guard let document = cleanDocument,
            let fileURL = document.fileURL,
            let type = document.fileType,
            let onDisk = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
        else { return }
        if let known = document.fileModificationDate, onDisk <= known { return }
        // The file may be mid-replace; a failed read is retried on the next change
        // event or activation rather than surfaced as an error.
        try? document.revert(toContentsOf: fileURL, ofType: type)
    }
}
