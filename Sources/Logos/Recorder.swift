import AVFoundation
import AudioToolbox

/// Records the microphone to a temporary mono WAV file and measures its spectrum
/// as it goes. It's started, stopped, and discarded on the app's audio queue and
/// read from the main thread; the state both touch is behind `lock`.
final class Recorder: @unchecked Sendable {
    let url: URL
    /// The input unit, set while recording. Core Audio's thread reads it in
    /// `render`, which runs only between the unit's start and its stop.
    private var unit: AudioUnit?
    private let file: AVAudioFile
    private let monoFormat: AVAudioFormat
    private let analyzer: Spectrum
    /// Writes audio to the file off Core Audio's thread.
    private let writes = DispatchQueue(label: "com.ninjudd.logos.recorder")
    private let lock = NSLock()
    private var bands = [Double](repeating: 0, count: Spectrum.bandCount)
    private var closed = false

    init(sampleRate: Double) throws {
        url = FileManager.default.temporaryDirectory.appending(path: "logos-\(UUID().uuidString).wav")
        monoFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
        file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        analyzer = Spectrum(sampleRate: sampleRate)
    }

    /// Starts recording from the microphone `inputDevice` names, at that
    /// microphone's own sample rate. Only that microphone is opened.
    static func start(inputDevice: String) throws -> Recorder {
        guard let device = AudioInput.recordingDevice(for: inputDevice, among: AudioInput.devices()) else {
            throw LogosError("No microphone available. Check microphone access.")
        }
        if device.isBluetooth { NSLog("Logos: recording from %@, a Bluetooth microphone", device.name) }
        let unit = try AudioInput.openUnit(for: device)
        let recorder: Recorder
        do {
            var hardware = AudioStreamBasicDescription()
            var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            try AudioInput.check(AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input,
                                                      AudioInput.inputBus, &hardware, &size),
                                 "read \(device.name)'s format")
            guard hardware.mSampleRate > 0, hardware.mChannelsPerFrame > 0 else {
                throw LogosError("No microphone available. Check microphone access.")
            }
            recorder = try Recorder(sampleRate: hardware.mSampleRate)
        } catch {
            AudioComponentInstanceDispose(unit)
            throw error
        }
        do {
            try recorder.run(unit)
        } catch {
            recorder.discard()
            throw LogosError("Couldn't start recording: \(error.localizedDescription)")
        }
        return recorder
    }

    /// Hands `unit` to the recorder, which records the first channel of its
    /// microphone and disposes of it when it stops.
    private func run(_ unit: AudioUnit) throws {
        self.unit = unit
        // Retained until `stop`, so Core Audio never calls back into a freed recorder.
        let context = Unmanaged.passRetained(self).toOpaque()
        var client = monoFormat.streamDescription.pointee
        try AudioInput.check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, AudioInput.inputBus,
                                                  &client, UInt32(MemoryLayout<AudioStreamBasicDescription>.size)),
                             "set the recording format")
        var callback = AURenderCallbackStruct(inputProc: { refCon, flags, time, bus, frames, _ in
            Unmanaged<Recorder>.fromOpaque(refCon).takeUnretainedValue().render(flags, time, bus, frames)
        }, inputProcRefCon: context)
        try AudioInput.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
                                                  &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)),
                             "set up recording")
        try AudioInput.check(AudioUnitInitialize(unit), "set up recording")
        try AudioInput.check(AudioOutputUnitStart(unit), "start the microphone")
    }

    /// Pulls a slice of audio from the microphone, on Core Audio's thread.
    private func render(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>,
                        _ bus: UInt32, _ frames: UInt32) -> OSStatus {
        guard let unit, let buffer = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: frames) else { return noErr }
        buffer.frameLength = frames
        let status = AudioUnitRender(unit, flags, time, bus, frames, buffer.mutableAudioBufferList)
        guard status == noErr else { return status }
        writes.async { self.append(buffer) }
        return noErr
    }

    /// Writes the first channel of a buffer to the file and updates the spectrum.
    func append(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        let frames = Int(buffer.frameLength)
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        if let mono = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: buffer.frameLength) {
            mono.frameLength = buffer.frameLength
            mono.floatChannelData![0].update(from: channels[0], count: frames)
            try? file.write(from: mono)
        }
        bands = analyzer.process(UnsafeBufferPointer(start: channels[0], count: frames))
    }

    /// Loudness per frequency band, low to high, each from 0 to 1.
    var spectrum: [Double] {
        lock.withLock { bands }
    }

    /// Stops recording and finishes the file so it can be read.
    func stop() {
        if let unit {
            AudioOutputUnitStop(unit)
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
            self.unit = nil
            // Balances the retain `run` took for Core Audio's callback.
            Unmanaged.passUnretained(self).release()
        }
        writes.sync {}
        lock.withLock {
            if !closed {
                closed = true
                file.close()
            }
        }
    }

    func discard() {
        stop()
        try? FileManager.default.removeItem(at: url)
    }
}
