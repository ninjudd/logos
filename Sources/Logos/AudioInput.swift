import AVFoundation
import CoreAudio

/// The microphones Logos can record from. By default it records from the Mac's
/// built-in microphone, whatever macOS's default input is, so plugging in an
/// audio interface or a monitor doesn't silently switch Logos to a device with
/// no mic attached.
enum AudioInput {
    struct Device: Equatable {
        var id: AudioDeviceID
        var uid: String
        var name: String
        var isBuiltIn: Bool
        /// AirPods and other Bluetooth microphones take a moment to start, so
        /// recordings from them usually miss the start of what you said.
        var isBluetooth = false
    }

    /// Why Logos recommends against a Bluetooth microphone, shown when one is chosen.
    static let bluetoothWarning = "Bluetooth microphones, such as AirPods, lag as they start, so Logos usually misses the beginning of what you say. Use the built-in microphone for dictation."

    /// `inputDevice` values with a meaning of their own; anything else is a device's UID.
    static let builtIn = "builtIn"
    static let systemDefault = "system"

    /// Every connected device with at least one input channel.
    static func devices() -> [Device] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard inputChannels(id) > 0, let uid = string(id, kAudioDevicePropertyDeviceUID) else { return nil }
            let transport = transportType(id)
            return Device(id: id, uid: uid, name: string(id, kAudioObjectPropertyName) ?? uid,
                          isBuiltIn: transport == kAudioDeviceTransportTypeBuiltIn,
                          isBluetooth: [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport))
        }
    }

    /// macOS's default input, if it's one of `devices`.
    static func defaultInput(among devices: [Device]) -> Device? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr else { return nil }
        return devices.first { $0.id == id }
    }

    /// The device Logos records from for an `inputDevice` setting: the one
    /// `resolve` picks, or macOS's default input when it picks none.
    static func recordingDevice(for setting: String, among devices: [Device]) -> Device? {
        recordingDevice(for: setting, among: devices, defaultInput: defaultInput(among: devices))
    }

    /// `recordingDevice(for:among:)` with macOS's default input given, so the
    /// choice can be worked out without reading the hardware.
    static func recordingDevice(for setting: String, among devices: [Device], defaultInput: Device?) -> Device? {
        resolve(setting, among: devices) ?? defaultInput
    }

    /// The device to record from for an `inputDevice` setting, or nil to use
    /// macOS's default input. A device that isn't connected falls back to the
    /// built-in microphone.
    static func resolve(_ setting: String, among devices: [Device]) -> Device? {
        let fallback = devices.first(where: \.isBuiltIn)
        switch setting {
        case Self.systemDefault: return nil
        case Self.builtIn: return fallback
        default: return devices.first { $0.uid == setting } ?? fallback
        }
    }

    /// The element of an input unit that carries the microphone's audio.
    static let inputBus: AudioUnitElement = 1

    /// Makes an input unit that records from `device` and nothing else. The
    /// device is set before the unit starts, so macOS's default input is never
    /// opened. AVAudioEngine's input node opens the default input first, which
    /// puts AirPods into their laggy call mode even when Logos then records
    /// from the built-in microphone.
    static func openUnit(for device: Device) throws -> AudioUnit {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Output,
                                                    componentSubType: kAudioUnitSubType_HALOutput,
                                                    componentManufacturer: kAudioUnitManufacturer_Apple,
                                                    componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &description) else { throw LogosError("The microphone isn't available") }
        var instance: AudioUnit?
        try check(AudioComponentInstanceNew(component, &instance), "open the microphone")
        guard let unit = instance else { throw LogosError("The microphone isn't available") }
        do {
            var on: UInt32 = 1, off: UInt32 = 0
            let flagSize = UInt32(MemoryLayout<UInt32>.size)
            try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, inputBus, &on, flagSize),
                      "record from \(device.name)")
            try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &off, flagSize),
                      "record from \(device.name)")
            var id = device.id
            try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                           &id, UInt32(MemoryLayout<AudioDeviceID>.size)),
                      "record from \(device.name)")
            return unit
        } catch {
            AudioComponentInstanceDispose(unit)
            throw error
        }
    }

    static func check(_ status: OSStatus, _ action: String) throws {
        guard status == noErr else { throw LogosError("Couldn't \(action) (error \(status))") }
    }

    // MARK: Core Audio properties

    private static func inputChannels(_ id: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                                 mScope: kAudioObjectPropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let buffers = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func transportType(_ id: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : 0
    }
}
