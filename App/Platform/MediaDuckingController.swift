import AudioToolbox
import CoreAudio
import Foundation

/// Gently ducks macOS default output volume during recording and restores the exact prior volume afterwards.
public final class MediaDuckingController: @unchecked Sendable {
    private let lock = NSLock()
    private var savedVolume: Float32?
    private var savedDeviceID: AudioDeviceID?
    private let duckFactor: Float32 = 0.25

    public init() {}

    deinit {
        restoreIfNeeded()
    }

    public func duckIfPossible() {
        lock.lock()
        defer { lock.unlock() }
        guard savedVolume == nil else { return }

        guard let deviceID = defaultOutputDeviceID(),
              let currentVolume = readVirtualMainVolume(deviceID: deviceID),
              currentVolume > 0.12 else {
            return
        }

        let targetVolume = max(0.05, currentVolume * duckFactor)
        if writeVirtualMainVolume(targetVolume, deviceID: deviceID) {
            savedVolume = currentVolume
            savedDeviceID = deviceID
        }
    }

    public func restoreIfNeeded() {
        lock.lock()
        let volumeToRestore = savedVolume
        let deviceID = savedDeviceID
        savedVolume = nil
        savedDeviceID = nil
        lock.unlock()

        if let volumeToRestore, let deviceID {
            _ = writeVirtualMainVolume(volumeToRestore, deviceID: deviceID)
        }
    }

    private func defaultOutputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr && deviceID != 0 ? deviceID : nil
    }

    private func readVirtualMainVolume(deviceID: AudioDeviceID) -> Float32? {
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume)
        return status == noErr ? volume : nil
    }

    private func writeVirtualMainVolume(_ volume: Float32, deviceID: AudioDeviceID) -> Bool {
        var mutableVolume = volume
        let size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        var isSettable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr,
              isSettable.boolValue else {
            return false
        }
        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &mutableVolume) == noErr
    }
}
