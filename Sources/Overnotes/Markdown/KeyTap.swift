import CoreGraphics
import Foundation

/// Sees every key press on its way to one process, and can hold it back or send
/// others in its place. Works on a thread of its own.
final class KeyTap: @unchecked Sendable {
    enum Verdict {
        case pass
        /// Looks at this key press again once `isReady`, and holds it and those
        /// after it until then.
        case hold(until: () -> Bool)
        /// Sends other key presses instead, and holds the ones after this until
        /// `isDone`. `then` always runs, even if the tap ends first.
        case replace(with: [CGEvent], until: () -> Bool, then: () -> Void)
    }

    typealias Handler = (CGEvent) -> Verdict

    private struct Hold {
        var keyPresses: [CGEvent]
        let isOver: () -> Bool
        var then: (() -> Void)?
        /// Counts checks, not time. A check takes about a millisecond, but far
        /// longer while the process hangs, which then gets the time it needs.
        var checksLeft = 500
    }

    private static let releaseMark: Int64 = 0x4F56_4E54
    /// Types nothing, in case the tap is gone when the mark arrives.
    private static let unusedKey: CGKeyCode = 0xFF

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
        // The thread keeps the tap alive until its run loop has nothing left to do.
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

    /// Stops listening. A hold in progress still finishes, on the tap's own thread.
    func invalidate() {
        CFMachPortInvalidate(port)
        CFRunLoopWakeUp(runLoop)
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
        case .hold(let isReady):
            guard let keyPress = keyPress.copy() else { return true }
            hold(Hold(keyPresses: [keyPress] + rest, isOver: isReady))
        case .replace(let events, let isDone, let then):
            events.forEach { $0.tapPostEvent(proxy) }
            hold(Hold(keyPresses: rest, isOver: isDone, then: then))
        }
        return false
    }

    // MARK: Holding

    /// Waiting inside the tap's callback would be no use: the key presses before
    /// this one also stay back until the callback returns.
    private func hold(_ hold: Hold) {
        held = hold
        checkHeldKeys(after: 0.001)
    }

    private func checkHeldKeys(after delay: TimeInterval) {
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + delay, 0, 0, 0) { [self] _ in
            guard var hold = held else { return }
            hold.checksLeft -= 1
            guard hold.isOver() || hold.checksLeft <= 0 else {
                held = hold
                return checkHeldKeys(after: 0.001)
            }
            hold.then?()
            hold.then = nil
            hold.checksLeft = 0
            held = hold
            if hold.keyPresses.isEmpty {
                held = nil
            } else if CFMachPortIsValid(port) {
                requestRelease()
                // Asks again in case the request got lost.
                checkHeldKeys(after: 0.05)
            } else {
                held = nil
                hold.keyPresses.forEach { $0.postToPid(pid) }
            }
        }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .commonModes)
    }

    /// Only the tap's callback can put events in the stream ahead of later ones,
    /// so send a marked event that brings us back there.
    private func requestRelease() {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: Self.unusedKey, keyDown: true) else { return }
        event.setIntegerValueField(.eventSourceUserData, value: Self.releaseMark)
        event.postToPid(pid)
    }

    private func releaseHeldKeys(_ proxy: CGEventTapProxy) {
        // A repeated request can arrive when the next hold has already begun.
        guard let hold = held, hold.checksLeft <= 0 else { return }
        held = nil
        for (index, keyPress) in hold.keyPresses.enumerated() {
            let rest = Array(hold.keyPresses[(index + 1)...])
            if decide(on: keyPress, followedBy: rest, proxy) { keyPress.tapPostEvent(proxy) }
            if held != nil { return }
        }
    }
}
