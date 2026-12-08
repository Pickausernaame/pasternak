import AVFoundation
import AppKit
import PasternakCore
import ScreenCaptureKit
import SwiftUI

/// Records an area or a window to an MP4 with ScreenCaptureKit (no audio, cursor shown).
/// Pasternak's own windows (the indicator) and ignored apps never appear in the video.
final class ScreenRecorder: NSObject, SCStreamDelegate, SCRecordingOutputDelegate, @unchecked Sendable {
    static let maxDuration: TimeInterval = 5 * 60

    private var stream: SCStream?
    private let lock = NSLock()
    private var finished: CheckedContinuation<Void, Never>?
    private var failure: Error?
    private var done = false
    let url: URL

    init(url: URL) { self.url = url }

    static func newFileURL() -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pasternak/Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return dir.appendingPathComponent("Recording \(f.string(from: Date())).mp4")
    }

    /// `rect` is global AppKit points on `display`; ignored when `window` is given.
    func start(rect: CGRect, display: DisplayInfo, window: CGWindowID?, hiddenApps: Set<String>) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let config = SCStreamConfiguration()
        config.showsCursor = true
        config.capturesAudio = false
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.captureResolution = .best
        let filter: SCContentFilter
        if let window, let scWindow = content.windows.first(where: { $0.windowID == window }) {
            filter = SCContentFilter(desktopIndependentWindow: scWindow)
            config.width = even(scWindow.frame.width * display.scale)
            config.height = even(scWindow.frame.height * display.scale)
        } else {
            guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else {
                throw CaptureError.displayNotFound
            }
            let hidden = content.windows.filter {
                $0.owningApplication?.processID == getpid() || hiddenApps.contains($0.owningApplication?.bundleIdentifier ?? "")
            }
            filter = SCContentFilter(display: scDisplay, excludingWindows: hidden)
            config.sourceRect = CGRect(x: rect.minX - display.frame.minX, y: display.frame.maxY - rect.maxY,
                                       width: rect.width, height: rect.height)
            config.width = even(rect.width * display.scale)
            config.height = even(rect.height * display.scale)
        }
        let outputConfig = SCRecordingOutputConfiguration()
        outputConfig.outputURL = url
        outputConfig.outputFileType = .mp4
        outputConfig.videoCodecType = .h264
        let output = SCRecordingOutput(configuration: outputConfig, delegate: self)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        self.stream = stream
    }

    /// Stops and waits until the file is finalized (at most a few seconds).
    func stop() async throws -> URL {
        guard let stream else { throw CaptureError.displayNotFound }
        self.stream = nil
        try? await stream.stopCapture()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let alreadyDone = lock.withLock { () -> Bool in
                if done { return true }
                finished = c
                return false
            }
            if alreadyDone { return c.resume() }
            Task { [self] in
                try? await Task.sleep(for: .seconds(4))
                finish()  // fallback if the delegate never calls back
            }
        }
        if let failure = lock.withLock({ failure }) { throw failure }
        return url
    }

    private func finish(_ error: Error? = nil) {
        let c: CheckedContinuation<Void, Never>? = lock.withLock {
            if let error, failure == nil { failure = error }
            done = true
            defer { finished = nil }
            return finished
        }
        c?.resume()
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) { finish() }
    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) { finish(error) }
    func stream(_ stream: SCStream, didStopWithError error: any Error) { finish(error) }

    private func even(_ v: CGFloat) -> Int { max(2, Int(v.rounded()) & ~1) }  // H.264 wants even sizes
}

/// A red outline around the recorded area and a small "● 0:07 Stop" pill. Both are Pasternak windows,
/// so ScreenCaptureKit leaves them out of the video.
@MainActor
final class RecordingIndicator {
    private var frame: NSPanel?
    private var pill: NSPanel?
    private let state = RecordingIndicatorState()

    func show(around rect: CGRect, onStop: @escaping () -> Void) {
        let outline = NSPanel(contentRect: rect.insetBy(dx: -3, dy: -3), styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        outline.isOpaque = false
        outline.backgroundColor = .clear
        outline.ignoresMouseEvents = true
        outline.level = .statusBar
        outline.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        outline.contentView = NSHostingView(rootView: RoundedRectangle(cornerRadius: 4)
            .strokeBorder(Color.red.opacity(0.85), style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
        outline.orderFrontRegardless()
        frame = outline

        let size = NSSize(width: 132, height: 34)
        let screen = NSScreen.screens.first { $0.frame.intersects(rect) }?.visibleFrame ?? rect
        var origin = CGPoint(x: rect.maxX - size.width, y: rect.maxY + 8)
        if origin.y + size.height > screen.maxY { origin.y = rect.maxY - size.height - 8 }  // no room above: inside
        origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - size.width - 8)
        let pill = NSPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        pill.isOpaque = false
        pill.backgroundColor = .clear
        pill.level = .statusBar
        pill.hasShadow = true
        pill.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        state.start = Date()
        pill.contentView = NSHostingView(rootView: RecordingPill(state: state, stop: onStop))
        pill.orderFrontRegardless()
        self.pill = pill
    }

    func hide() {
        frame?.orderOut(nil)
        pill?.orderOut(nil)
        frame = nil
        pill = nil
    }
}

@MainActor @Observable
final class RecordingIndicatorState {
    var start = Date()
}

struct RecordingPill: View {
    let state: RecordingIndicatorState
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(.red).frame(width: 9, height: 9)
            TimelineView(.periodic(from: state.start, by: 1)) { context in
                let s = Int(context.date.timeIntervalSince(state.start))
                Text(String(format: "%d:%02d", s / 60, s % 60)).monospacedDigit()
            }
            Button("Stop", action: stop)
                .buttonStyle(HoverButtonStyle())
                .help(ShortcutStore().shortcut(for: .recordScreen).map { "Stop recording (\($0.display))" } ?? "Stop recording")
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: Capsule())
    }
}
