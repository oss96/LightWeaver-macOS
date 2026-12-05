import Foundation

/// One entry of mpv's `audio-device-list`.
public struct MpvAudioDevice: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let description: String

    public init(name: String, description: String? = nil) {
        self.name = name
        if let description, !description.isEmpty {
            self.description = description
        } else {
            self.description = name
        }
    }

    /// The output driver the picker offers: mpv's default on macOS, the one `auto` resolves to.
    public static let pickerDriver = "coreaudio"

    /// The mpv output driver this device is reached through, such as `coreaudio`.
    public var driver: String? {
        let parts = name.split(separator: "/", maxSplits: 1)
        return parts.count == 2 ? String(parts[0]) : nil
    }

    /// The device's UID in its output driver, the part after `coreaudio/`.
    public var uid: String? {
        let parts = name.split(separator: "/", maxSplits: 1)
        return parts.count == 2 ? String(parts[1]) : nil
    }

    /// One entry per physical device, since mpv lists each device once per output driver,
    /// and only devices macOS would use as an output, plus `inUse` whatever it is, so the
    /// output playing now always has a row to show it and a way back to it.
    public static func pickerChoices(
        in devices: [MpvAudioDevice],
        inUse: String? = nil,
        canBeDefaultOutput: (String) -> Bool = CoreAudioOutputs.canBeDefaultOutput(uid:)
    ) -> [MpvAudioDevice] {
        devices.filter { device in
            guard device.driver == pickerDriver, let uid = device.uid else { return false }
            return device.name == inUse || canBeDefaultOutput(uid)
        }
    }

    /// The picker row for the output in use: while mpv follows the system output (`auto`),
    /// the device macOS plays through, when CoreAudio names one.
    public static func pickerSelection(current: String, systemOutputUID: String?) -> String {
        guard current == "auto", let systemOutputUID else { return current }
        return "\(pickerDriver)/\(systemOutputUID)"
    }

    /// Parses the JSON array returned by mpv's `audio-device-list` property.
    public static func parseAudioDeviceList(json: String?) -> [MpvAudioDevice] {
        guard let json, let data = json.data(using: .utf8) else {
            return []
        }
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }

        var devices: [MpvAudioDevice] = []
        for item in array {
            guard let name = item["name"] as? String, !name.isEmpty else {
                continue
            }
            let desc = item["description"] as? String
            devices.append(MpvAudioDevice(name: name, description: desc))
        }
        return devices
    }
}
