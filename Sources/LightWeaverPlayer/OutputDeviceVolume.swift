import CoreAudio
import Foundation

/// The volume control of the output the player plays through.
@MainActor
public protocol OutputVolumeControl: AnyObject {
    /// The device's volume, 0–100, or nil when the device has no volume of its own.
    var level: Double? { get }
    /// Sets the device's volume, 0–100.
    func setLevel(_ level: Double)
    /// Whether the device has a mute of its own.
    var hasMute: Bool { get }
    /// Whether the device itself is muted; false when it has no mute.
    var isMuted: Bool { get }
    /// Mutes or unmutes the device itself.
    func setMuted(_ muted: Bool)
    /// Called whenever the device's volume or mute changes, from anywhere, or the default
    /// output changes to another device.
    var onChange: (() -> Void)? { get set }
    /// Stops listening for changes.
    func invalidate()
}

/// The hardware volume of one CoreAudio output, or of the system default output for "auto".
@MainActor
public final class OutputDeviceVolume: OutputVolumeControl {
    public var onChange: (() -> Void)?
    private let uid: String?
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var listeners: [Listener] = []

    /// One registered CoreAudio property listener, kept so it can be removed again.
    private struct Listener {
        let object: AudioObjectID
        let address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }

    /// Watches the device behind an mpv audio-device name such as "coreaudio/<uid>" or "auto".
    public init(mpvDevice: String) {
        uid = Self.uid(forMpvDevice: mpvDevice)
        bind()
    }

    /// The CoreAudio UID inside an mpv device name, or nil for the system default.
    nonisolated static func uid(forMpvDevice name: String) -> String? {
        guard name != "auto", let slash = name.firstIndex(of: "/") else { return nil }
        let uid = String(name[name.index(after: slash)...])
        return uid.isEmpty ? nil : uid
    }

    /// The level of the volume the app can set. A device whose volume can only be read has
    /// none, so the player keeps its own volume there.
    public var level: Double? {
        let elements = elements(of: kAudioDevicePropertyVolumeScalar, settable: true)
        guard !elements.isEmpty else { return nil }
        let values = elements.compactMap { scalar(element: $0) }
        guard !values.isEmpty else { return nil }
        let average = Double(values.reduce(0, +) / Float(values.count))
        return (average * 1000).rounded() / 10
    }

    public func setLevel(_ level: Double) {
        var value = Float32(min(100, max(0, level)) / 100)
        for element in elements(of: kAudioDevicePropertyVolumeScalar, settable: true) {
            var address = Self.address(kAudioDevicePropertyVolumeScalar, element: element)
            AudioObjectSetPropertyData(
                deviceID, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value
            )
        }
    }

    public var hasMute: Bool {
        !elements(of: kAudioDevicePropertyMute, settable: true).isEmpty
    }

    public var isMuted: Bool {
        let elements = elements(of: kAudioDevicePropertyMute, settable: false)
        return !elements.isEmpty && elements.allSatisfy { element in
            var address = Self.address(kAudioDevicePropertyMute, element: element)
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr
                && value != 0
        }
    }

    public func setMuted(_ muted: Bool) {
        var value: UInt32 = muted ? 1 : 0
        for element in elements(of: kAudioDevicePropertyMute, settable: true) {
            var address = Self.address(kAudioDevicePropertyMute, element: element)
            AudioObjectSetPropertyData(
                deviceID, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value
            )
        }
    }

    isolated deinit {
        invalidate()
    }

    public func invalidate() {
        for listener in listeners {
            var address = listener.address
            AudioObjectRemovePropertyListenerBlock(listener.object, &address, .main, listener.block)
        }
        listeners = []
    }

    private func bind() {
        invalidate()
        deviceID = Self.resolveDevice(uid: uid)
        for selector in [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
            let watched = Set(
                elements(of: selector, settable: false) + elements(of: selector, settable: true)
            )
            for element in watched {
                let address = Self.address(selector, element: element)
                listen(on: deviceID, address: address) { [weak self] in self?.onChange?() }
            }
        }
        guard uid == nil else { return }
        let defaultOutput = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        listen(on: AudioObjectID(kAudioObjectSystemObject), address: defaultOutput) { [weak self] in
            guard let self else { return }
            self.bind()
            self.onChange?()
        }
    }

    private func listen(
        on object: AudioObjectID,
        address: AudioObjectPropertyAddress,
        _ action: @escaping @MainActor () -> Void
    ) {
        var address = address
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            MainActor.assumeIsolated { action() }
        }
        if AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr {
            listeners.append(Listener(object: object, address: address, block: block))
        }
    }

    /// The main element when the device has the property there, otherwise its first two
    /// channels.
    private func elements(
        of selector: AudioObjectPropertySelector, settable: Bool
    ) -> [AudioObjectPropertyElement] {
        Self.usableElements { element in
            var address = Self.address(selector, element: element)
            guard AudioObjectHasProperty(deviceID, &address) else { return false }
            guard settable else { return true }
            var isSettable: DarwinBoolean = false
            return AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr
                && isSettable.boolValue
        }
    }

    /// The main element when it is usable, otherwise the usable ones of the first two channels.
    nonisolated static func usableElements(
        where isUsable: (AudioObjectPropertyElement) -> Bool
    ) -> [AudioObjectPropertyElement] {
        let candidates: [[AudioObjectPropertyElement]] = [[kAudioObjectPropertyElementMain], [1, 2]]
        for group in candidates {
            let usable = group.filter(isUsable)
            if !usable.isEmpty { return usable }
        }
        return []
    }

    private func scalar(element: AudioObjectPropertyElement) -> Float32? {
        var address = Self.address(kAudioDevicePropertyVolumeScalar, element: element)
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func address(
        _ selector: AudioObjectPropertySelector, element: AudioObjectPropertyElement
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element
        )
    }

    private static func resolveDevice(uid: String?) -> AudioObjectID {
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard let uid else {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID
            )
            return deviceID
        }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let uidString = uid as CFString
        var qualifier: Unmanaged<CFString> = .passUnretained(uidString)
        withExtendedLifetime(uidString) {
            _ = AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                UInt32(MemoryLayout<Unmanaged<CFString>>.size),
                &qualifier,
                &size,
                &deviceID
            )
        }
        return deviceID
    }
}
