import AudioToolbox
import SpectreloCore
import UserNotifications

/// Which sound ends a study time. The phone wants it as a file in its own place, so it is written there once.
enum EndSounds {
    static var chosen: EndSound {
        get { UserDefaults.standard.string(forKey: "focus-sound").flatMap(EndSound.init) ?? .chime }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "focus-sound") }
    }
    private static func place(_ s: EndSound) -> URL? {
        let folder = URL.libraryDirectory.appending(path: "Sounds"), file = folder.appending(path: s.file)
        if FileManager.default.fileExists(atPath: file.path()) { return file }
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try s.wave().write(to: file, options: .atomic); return file } catch { return nil }
    }
    static var forNotification: UNNotificationSound { place(chosen) == nil ? .default : UNNotificationSound(named: UNNotificationSoundName(chosen.file)) }
    private static var playing: SystemSoundID = 0
    /// Heard when it is chosen; quiet when the phone is on silent.
    static func play(_ s: EndSound) {
        if playing != 0 { AudioServicesDisposeSystemSoundID(playing); playing = 0 }
        if let u = place(s), AudioServicesCreateSystemSoundID(u as CFURL, &playing) == noErr { AudioServicesPlaySystemSound(playing) }
    }
}
