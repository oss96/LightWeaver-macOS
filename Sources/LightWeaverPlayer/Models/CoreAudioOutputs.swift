import CoreAudio
import Foundation

/// What CoreAudio says about an output device, looked up by its UID.
public enum CoreAudioOutputs {
    /// Whether macOS would use the device as an output, as its Sound settings list them.
    /// Helper outputs such as "Background Music (UI Sounds)" answer no. A device CoreAudio
    /// cannot find, or that does not say, counts as usable.
    public static func canBeDefaultOutput(uid: String) -> Bool {
        let device = deviceID(uid: uid)
        guard device != kAudioObjectUnknown else { return true }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceCanBeDefaultDevice,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &address) else { return true }
        var value: UInt32 = 1
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        return status != noErr || value != 0
    }

    /// The UID of the output macOS currently plays system sound through.
    public static func defaultOutputUID() -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        ) == noErr, device != kAudioObjectUnknown else { return nil }
        var uidAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid: Unmanaged<CFString>?
        var uidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &uidAddress, 0, nil, &uidSize, &uid) == noErr,
              let uid
        else { return nil }
        return uid.takeRetainedValue() as String
    }

    private static func deviceID(uid: String) -> AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let uidString = uid as CFString
        var qualifier: Unmanaged<CFString> = .passUnretained(uidString)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        withExtendedLifetime(uidString) {
            _ = AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                UInt32(MemoryLayout<Unmanaged<CFString>>.size),
                &qualifier,
                &size,
                &device
            )
        }
        return device
    }
}
