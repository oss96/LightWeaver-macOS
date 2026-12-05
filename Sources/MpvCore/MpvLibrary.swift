import Libmpv

/// The libmpv client library as linked into this build.
///
/// This is the only type in LightWeaver that touches libmpv's C API surface directly. Every
/// other module goes through `LightWeaverPlayer`. That boundary exists so the choice
/// between a dynamic and a static libmpv stays a build-graph decision — see
/// `Vendor/mpv/README.md` for why LightWeaver ships the dynamic one.
public enum MpvLibrary {
    /// The `MPV_CLIENT_API_VERSION` the linked library was built against, as
    /// `(major, minor)`.
    ///
    /// Reading this proves the dylib resolved and loaded, which is why it is the assertion
    /// the smoke test makes.
    public static var clientAPIVersion: (major: UInt16, minor: UInt16) {
        let raw = mpv_client_api_version()
        return (major: UInt16(raw >> 16), minor: UInt16(raw & 0xFFFF))
    }

    /// `clientAPIVersion` formatted as `"major.minor"`, for logs and the diagnostics pane.
    public static var clientAPIVersionDescription: String {
        let version = clientAPIVersion
        return "\(version.major).\(version.minor)"
    }
}
