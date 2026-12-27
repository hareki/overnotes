import CoreGraphics
import Foundation

/// Sees every key press on its way to one process, and can hold it back or send
/// others in its place. Works on a thread of its own.
final class KeyTap: @unchecked Sendable {
    enum Verdict {
        case pass
        case replace(with: [CGEvent])
        /// Holds this key press, and those after it, until `isReady` or the time
        /// limit. `then` runs before they are looked at again.
        case hold(until: () -> Bool, limit: Duration, then: () -> Void = {})
        /// Like `replace`, but holds the key presses after this one.
        case replaceAndHold(with: [CGEvent], until: () -> Bool, limit: Duration, then: () -> Void)
    }

    typealias Handler = (CGEvent) -> Verdict

    private struct Hold {
        var keyPresses: [CGEvent]
        let isReady: () -> Bool
        let deadline: ContinuousClock.Instant
        var then: (() -> Void)?
    }

    private static let releaseMark: Int64 = 0x4F56_4E54

    private let pid: pid_t
    private let handler: Handler
    private var port: CFMachPort!
    private var runLoop: CFRunLoop!
    private var held: Hold?

    init?(pid: pid_t, handler: @escaping Handler) {
        self.pid = pid
        self.handler = handler
        // Placed at the process, after system-wide taps such as OpenKey's: it gets
        // what Notes would get, and nothing meant for other apps.
        port = CGEvent.tapCreateForPid(
            pid: pid, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventType.keyDown.rawValue,
            callback: { proxy, type, event, context in
                let tap = Unmanaged<KeyTap>.fromOpaque(context!).takeUnretainedValue()
                return tap.receive(event, type, proxy) ? Unmanaged.passUnretained(event) : nil
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard port != nil else { return nil }

        let started = DispatchSemaphore(value: 0)
        // The thread keeps the tap alive until `invalidate` ends its run loop.
        let thread = Thread { [self] in
            runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(runLoop, CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            started.signal()
            CFRunLoopRun()
        }
        thread.name = "Overnotes key tap"
        thread.qualityOfService = .userInteractive
        thread.stackSize = 512 * 1024
        thread.start()
        started.wait()
    }

    func invalidate() {
        CFMachPortInvalidate(port)
        CFRunLoopStop(runLoop)
    }

    /// Returns whether the event goes on to the process.
    private func receive(_ event: CGEvent, _ type: CGEventType, _ proxy: CGEventTapProxy) -> Bool {
        switch type {
        case .keyDown where event.getIntegerValueField(.eventSourceUserData) == Self.releaseMark:
            releaseHeldKeys(proxy)
            return false
        case .keyDown where held != nil:
            event.copy().map { held?.keyPresses.append($0) }
            return false
        case .keyDown:
            return decide(on: event, followedBy: [], proxy)
        case .tapDisabledByTimeout:
            CGEvent.tapEnable(tap: port, enable: true)
            return true
        default:
            return true
        }
    }

    /// Returns whether the key press goes on as it is.
    private func decide(on keyPress: CGEvent, followedBy rest: [CGEvent], _ proxy: CGEventTapProxy) -> Bool {
        switch handler(keyPress) {
        case .pass:
            return true
        case .replace(let events):
            events.forEach { $0.tapPostEvent(proxy) }
        case .hold(let isReady, let limit, let then):
            guard let keyPress = keyPress.copy() else { return true }
            hold([keyPress] + rest, until: isReady, limit: limit, then: then)
        case .replaceAndHold(let events, let isReady, let limit, let then):
            events.forEach { $0.tapPostEvent(proxy) }
            hold(rest, until: isReady, limit: limit, then: then)
        }
        return false
    }

    // MARK: Holding

    /// Waiting inside the tap's callback would be no use: the key presses before
    /// this one also stay back until the callback returns.
    private func hold(
        _ keyPresses: [CGEvent], until isReady: @escaping () -> Bool, limit: Duration, then: @escaping () -> Void
    ) {
        held = Hold(keyPresses: keyPresses, isReady: isReady, deadline: .now + limit, then: then)
        checkHeldKeys(after: 0.001)
    }

    private func checkHeldKeys(after delay: TimeInterval) {
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + delay, 0, 0, 0) { [self] _ in
            guard let held else { return }
            guard held.isReady() || .now > held.deadline else { return checkHeldKeys(after: 0.001) }
            held.then?()
            self.held?.then = nil
            if held.keyPresses.isEmpty {
                self.held = nil
            } else {
                requestRelease()
                // Asks again in case the request got lost.
                checkHeldKeys(after: 0.05)
            }
        }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .commonModes)
    }

    /// Only the tap's callback can put events in the stream ahead of later ones,
    /// so send a marked event that brings us back there.
    private func requestRelease() {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) else { return }
        event.setIntegerValueField(.eventSourceUserData, value: Self.releaseMark)
        event.postToPid(pid)
    }

    private func releaseHeldKeys(_ proxy: CGEventTapProxy) {
        guard let keyPresses = held?.keyPresses, held?.then == nil else { return }
        held = nil
        for (index, keyPress) in keyPresses.enumerated() {
            let rest = Array(keyPresses[(index + 1)...])
            if decide(on: keyPress, followedBy: rest, proxy) { keyPress.tapPostEvent(proxy) }
            if held != nil { return }
        }
    }
}
