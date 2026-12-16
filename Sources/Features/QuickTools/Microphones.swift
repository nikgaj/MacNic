import CoreAudio
import Foundation

/// Mutes and unmutes every microphone, so it works for whichever one an app uses.
/// Changing this needs no microphone permission: nothing is recorded.
final class Microphones {
    /// UIDs of the microphones we muted. Saved, so they can be unmuted even after a crash.
    private static let mutedKey = "quickTools.mutedMicrophones"
    private let defaults = UserDefaults.standard
    private var listener: AudioObjectPropertyListenerBlock?

    private(set) var isMuted = false

    /// Returns false when no microphone could be muted.
    func mute() -> Bool {
        isMuted = true
        muteConnected()
        guard !savedUIDs.isEmpty || inputs().contains(where: Self.isMuted) else {
            isMuted = false
            return false
        }
        listenForNewDevices()
        return true
    }

    func unmute() {
        isMuted = false
        stopListening()
        let mine = Set(savedUIDs)
        for device in inputs() where Self.uid(of: device).map(mine.contains) == true {
            Self.setMuted(device, false)
        }
        defaults.removeObject(forKey: Self.mutedKey)
    }

    /// Undoes a mute that was left behind because MacNic didn't quit normally.
    func restoreAfterCrash() {
        if !isMuted, !savedUIDs.isEmpty { unmute() }
    }

    private var savedUIDs: [String] { defaults.stringArray(forKey: Self.mutedKey) ?? [] }

    private func muteConnected() {
        var saved = savedUIDs
        for device in inputs() where !Self.isMuted(device) {
            // Ones the user had already muted elsewhere are left alone, and stay muted afterwards.
            if Self.setMuted(device, true), let uid = Self.uid(of: device), !saved.contains(uid) { saved.append(uid) }
        }
        defaults.set(saved, forKey: Self.mutedKey)
    }

    // MARK: Newly connected microphones

    private func listenForNewDevices() {
        guard listener == nil else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            if self?.isMuted == true { self?.muteConnected() }
        }
        var address = Self.address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        listener = block
    }

    private func stopListening() {
        guard let listener else { return }
        var address = Self.address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        self.listener = nil
    }

    // MARK: Core Audio

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// Devices that can record and be muted.
    private func inputs() -> [AudioDeviceID] {
        var list = Self.address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return [] }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &devices) == noErr else { return [] }
        return devices.filter { device in
            var streams = Self.address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { return false }
            var mute = Self.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)
            var settable: DarwinBoolean = false
            return AudioObjectHasProperty(device, &mute)
                && AudioObjectIsPropertySettable(device, &mute, &settable) == noErr && settable.boolValue
        }
    }

    private static func isMuted(_ device: AudioDeviceID) -> Bool {
        var mute = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &mute, 0, nil, &size, &value) == noErr && value != 0
    }

    @discardableResult
    private static func setMuted(_ device: AudioDeviceID, _ muted: Bool) -> Bool {
        var mute = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)
        var value: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(device, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    private static func uid(of device: AudioDeviceID) -> String? {
        var property = address(kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
