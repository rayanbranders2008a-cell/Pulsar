import SwiftUI
import AVFoundation
import MediaPlayer

struct Song: Codable, Identifiable {
    let id: UUID
    let file: String
    let title: String
    let artist: String
    let album: String
    var liked = false
    var blocked: Bool?
    var url: URL { URL.documentsDirectory.appending(path: file) }
    var art: URL { URL.documentsDirectory.appending(path: id.uuidString + ".jpg") }
    var image: UIImage? { UIImage(contentsOfFile: art.path) }
}

@Observable final class Player: NSObject, AVAudioPlayerDelegate {
    private static let index = URL.documentsDirectory.appending(path: "library.json")
    var songs: [Song] = []
    var current: Song?
    var playing = false
    var shuffle = false
    var looping = false
    var speed = UserDefaults.standard.object(forKey: "speed") as? Double ?? 1 {
        didSet {
            UserDefaults.standard.set(speed, forKey: "speed")
            audio?.rate = Float(speed)
            processed?.rate = Float(speed)
            if playing { publish() }
        }
    }
    var sleepUntil: Date?
    private var sleepTask: Task<Void, Never>?
    var recent = UserDefaults.standard.stringArray(forKey: "recent") ?? [] {
        didSet { UserDefaults.standard.set(recent, forKey: "recent") }
    }

    func reload() {
        guard let data = try? Data(contentsOf: Self.index),
              let saved = try? JSONDecoder().decode([Song].self, from: data) else { return }
        songs = saved
    }

    func sleep(after minutes: Int, music: Streaming) {
        sleepTask?.cancel()
        sleepUntil = nil
        guard minutes > 0 else { return }
        sleepUntil = Date.now.addingTimeInterval(Double(minutes * 60))
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(minutes * 60)) } catch { return }
            if self?.playing == true { self?.pause() }
            music.pauseForSleep()
            self?.sleepUntil = nil
        }
    }
    var failure: LocalizedStringKey?
    var importing = false
    var output = ""
    private var audio: AVAudioPlayer?
    private var processed: EqualizedTrack?
    var gains: [Float] = {
        let saved = UserDefaults.standard.array(forKey: "eqGains") as? [Float] ?? []
        return saved.count == EqualizedTrack.frequencies.count ? saved : Array(repeating: 0, count: EqualizedTrack.frequencies.count)
    }() {
        didSet {
            UserDefaults.standard.set(gains, forKey: "eqGains")
            if let processed { processed.configure(gains) }
            else if current != nil && playing && gains.contains(where: { $0 != 0 }) { resume() }
        }
    }

    private func discardProcessor() {
        processed?.stop()
        processed = nil
    }

    private var queue: [UUID] = []
    private var previous: [UUID] = []
    private let session = AVAudioSession.sharedInstance()
    var duration: Double { audio?.duration ?? 0 }
    var position: Double { processed?.position ?? audio?.currentTime ?? 0 }

    override init() {
        super.init()
        if let data = try? Data(contentsOf: Self.index) {
            songs = (try? JSONDecoder().decode([Song].self, from: data)) ?? []
        }
        let remote = MPRemoteCommandCenter.shared()
        bind(remote.playCommand) { $0.resume() }
        bind(remote.pauseCommand) { $0.pause() }
        bind(remote.togglePlayPauseCommand) { $0.toggle() }
        bind(remote.nextTrackCommand) { $0.step(1) }
        bind(remote.previousTrackCommand) { $0.step(-1) }
        remote.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.seek(seconds) }
            return .success
        }
        NotificationCenter.default.addObserver(self, selector: #selector(route), name: AVAudioSession.routeChangeNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(interruption), name: AVAudioSession.interruptionNotification, object: session)
        updateOutput()
    }

    private func bind(_ command: MPRemoteCommand, _ action: @escaping @MainActor (Player) -> Void) {
        command.addTarget { [weak self] _ in
            Task { @MainActor in if let self { action(self) } }
            return .success
        }
    }

    private func updateOutput() {
        output = session.currentRoute.outputs.first?.portName ?? ""
    }

    @objc nonisolated private func route(_ note: Notification) {
        let unplugged = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        Task { @MainActor in
            updateOutput()
            if unplugged { pause() }
        }
    }

    @objc nonisolated private func interruption(_ note: Notification) {
        if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
            Task { @MainActor in pause() }
        }
    }

    func add(_ urls: [URL]) async {
        importing = true
        defer { importing = false }
        for source in urls {
            do {
                let song = try await Self.copySong(source)
                songs.insert(song, at: 0)
                queue.append(song.id)
                save()
            } catch { failure = Copy.failed }
        }
    }

    @concurrent private static func copySong(_ source: URL) async throws -> Song {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let id = UUID()
        let file = id.uuidString + "." + source.pathExtension
        let url = URL.documentsDirectory.appending(path: file)
        try FileManager.default.copyItem(at: source, to: url)
        do {
            let test = try AVAudioPlayer(contentsOf: url)
            guard test.duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        let metadata = (try? await AVURLAsset(url: url).load(.commonMetadata)) ?? []
        func item(_ key: AVMetadataKey) -> AVMetadataItem? {
            metadata.first { $0.commonKey == key }
        }
        let title = try? await item(.commonKeyTitle)?.load(.stringValue)
        let artist = try? await item(.commonKeyArtist)?.load(.stringValue)
        let album = try? await item(.commonKeyAlbumName)?.load(.stringValue)
        if let data = try? await item(.commonKeyArtwork)?.load(.dataValue) {
            try? data.write(to: URL.documentsDirectory.appending(path: id.uuidString + ".jpg"))
        }
        return Song(id: id, file: file, title: title ?? source.deletingPathExtension().lastPathComponent,
                    artist: artist ?? "", album: album ?? "")
    }

    func save() {
        do { try JSONEncoder().encode(songs).write(to: Self.index, options: .atomic) }
        catch { failure = Copy.failed }
    }

    func resetLibrary() {
        let copies = songs
        do {
            try JSONEncoder().encode([Song]()).write(to: Self.index, options: .atomic)
        } catch { failure = Copy.failed; return }
        if playing { pause() }
        discardProcessor()
        audio = nil
        current = nil
        songs = []
        previous = []
        queue = []
        recent = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        for song in copies {
            try? FileManager.default.removeItem(at: song.url)
            try? FileManager.default.removeItem(at: song.art)
        }
    }

    func remove(_ song: Song) {
        if current?.id == song.id {
            pause()
            discardProcessor()
            audio = nil
            current = nil
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
        recent.removeAll { $0 == song.id.uuidString }
        songs.removeAll { $0.id == song.id }
        queue.removeAll { $0 == song.id }
        previous.removeAll { $0 == song.id }
        save()
        try? FileManager.default.removeItem(at: song.url)
        try? FileManager.default.removeItem(at: song.art)
    }

    func block(_ song: Song, enabled: Bool) {
        guard let index = songs.firstIndex(where: { $0.id == song.id }) else { return }
        songs[index].blocked = enabled
        if enabled {
            queue.removeAll { $0 == song.id }
            previous.removeAll { $0 == song.id }
            if current?.id == song.id {
                if playing { pause() }
                discardProcessor()
                audio = nil
                current = nil
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            }
        }
        save()
    }

    func select(_ song: Song, in list: [Song]) {
        if UserDefaults.standard.bool(forKey: "globalShuffle") { shuffle = true }
        queue = list.filter { $0.blocked != true }.map(\.id)
        previous = []
        open(song)
    }

    private func open(_ song: Song) {
        do {
            let player = try AVAudioPlayer(contentsOf: song.url)
            discardProcessor()
            audio?.stop()
            audio = player
            current = song
            player.delegate = self
            player.enableRate = true
            player.rate = Float(speed)
            resume()
            let defaults = UserDefaults.standard
            if playing && !defaults.bool(forKey: "privateMode") && !defaults.bool(forKey: "disableActivity") {
                recent = [song.id.uuidString] + recent.filter { $0 != song.id.uuidString }.prefix(49)
            }
        } catch { failure = Copy.error }
    }

    func toggle() { playing ? pause() : resume() }

    func resume() {
        guard let audio else { return }
        do {
            try session.setCategory(.playback)
            try session.setActive(true)
            if processed == nil, gains.contains(where: { $0 != 0 }), let url = current?.url {
                let track = try EqualizedTrack(url: url, gains: gains, speed: speed)
                track.finished = { [weak self] in self?.finishedSong() }
                audio.pause()
                track.seek(audio.currentTime)
                processed = track
            }
            if let processed {
                try processed.play()
                playing = true
            } else {
                playing = audio.play()
            }
            if !playing { failure = Copy.error }
            updateOutput()
            publish()
        } catch {
            if let processed { audio.currentTime = processed.position }
            discardProcessor()
            playing = audio.isPlaying
            failure = Copy.error
        }
    }

    func pause() {
        processed?.pause()
        audio?.pause()
        playing = false
        publish()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    func seek(_ time: Double) {
        if let processed { processed.seek(time) } else { audio?.currentTime = time }
        publish()
    }

    func step(_ delta: Int) {
        guard let current, let i = queue.firstIndex(of: current.id) else { return }
        var id = queue[(i + delta + queue.count) % queue.count]
        if delta < 0, let last = previous.popLast() { id = last }
        if delta > 0 {
            previous.append(current.id)
            if shuffle { id = queue.filter { $0 != current.id }.randomElement() ?? id }
        }
        if let song = songs.first(where: { $0.id == id }) { open(song) }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor in
            guard let audio, ObjectIdentifier(audio) == identity else { return }
            if !flag { pause(); failure = Copy.error }
            else { finishedSong() }
        }
    }

    private func finishedSong() {
        if looping { seek(0); resume() }
        else if UserDefaults.standard.bool(forKey: "stopAfterSong") || (!shuffle && current?.id == queue.last) { pause(); seek(0) }
        else { step(1) }
    }

    private func publish() {
        guard let current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: current.title,
            MPMediaItemPropertyArtist: current.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0.0
        ]
        if let image = current.image ?? UIImage(named: "Fallback") {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
