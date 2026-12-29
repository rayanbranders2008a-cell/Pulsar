import UniformTypeIdentifiers
import SwiftUI

struct PlaybackSettings: View {
    @Environment(Player.self) private var player
    @Environment(Streaming.self) private var music
    @AppStorage("stopAfterSong") private var stopAfterSong = false
    @AppStorage("fade") private var fade = 0
    @AppStorage("showEQ") private var showEQ = false
    @AppStorage("artwork") private var artwork = true
    @AppStorage("lyrics") private var lyrics = false
    @AppStorage("globalShuffle") private var globalShuffle = false

    var body: some View {
        @Bindable var player = player
        List {
            NavigationLink { EqualizerSettings() } label: { Label(Copy.eq, systemImage: "slider.vertical.3") }
            Toggle(isOn: $showEQ) { Label(Copy.showEQ, systemImage: "chart.bar.fill") }
            Menu {
                Button(Copy.off) { player.sleep(after: 0, music: music) }
                ForEach([5, 10, 15, 30, 45, 60, 90], id: \.self) { minutes in
                    Button(String(minutes) + " min") { player.sleep(after: minutes, music: music) }
                }
            } label: {
                HStack {
                    Label(Copy.sleep, systemImage: "moon")
                    Spacer()
                    if let end = player.sleepUntil { Text(end, style: .timer).monospacedDigit().fixedSize() }
                    else { Text(Copy.off).foregroundStyle(.secondary) }
                }
            }
            Toggle(isOn: Binding(get: { !stopAfterSong }, set: { stopAfterSong = !$0 })) {
                Label(Copy.autoplay, systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            Toggle(isOn: $globalShuffle) { Label(Copy.global, systemImage: "shuffle") }
                .onChange(of: globalShuffle) { _, value in
                    player.shuffle = value
                    music.setShuffle(value)
                }
            Section {
                Picker(selection: $fade) {
                    Text(Copy.off).tag(0)
                    ForEach(1...12, id: \.self) { value in Text(String(value) + " s").tag(value) }
                } label: { Label(Copy.fade, systemImage: "arrow.left.arrow.right") }
                .onChange(of: fade) { _, value in music.setFade(value) }
                LabeledContent {
                    Text(music.quality)
                } label: { Label(Copy.quality, systemImage: "hifispeaker") }
            } header: { Text(verbatim: "Apple Music") }
            Section(Copy.sounds) {
                NavigationLink {
                    List {
                        Toggle(Copy.artwork, isOn: $artwork)
                        Toggle(Copy.showLyrics, isOn: $lyrics)
                    }.settingsStyle(Copy.screen)
                } label: { Label(Copy.screen, systemImage: "play.rectangle") }
                Picker(selection: $player.speed) {
                    ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { speed in
                        Text(speed.formatted() + "×").tag(speed)
                    }
                } label: { Label(Copy.speed, systemImage: "speedometer") }
                Toggle(isOn: $player.looping) { Label(Copy.loop, systemImage: "repeat.1") }
                HStack {
                    Label(Copy.output, systemImage: "headphones")
                    Spacer()
                    Text(player.output).foregroundStyle(.secondary)
                    OutputPicker().frame(width: 44, height: 44)
                }
            }
            if let url = URL(string: UIApplication.openSettingsURLString) {
                Link(destination: url) { Label { Text(verbatim: "Apple Music") } icon: { Image(systemName: "music.note") } }
            }
        }.settingsStyle(Copy.reader)
    }
}

struct LibrarySettings: View {
    @Environment(Player.self) private var player
    @AppStorage("swipe") private var swipe = true
    @AppStorage("thumbs") private var thumbs = true
    @AppStorage("haptic") private var haptic = true
    @AppStorage("length") private var length = false
    @State private var reset = false
    @State private var picker = false
    @State private var reloaded = false
    var body: some View {
        List {
            Toggle(isOn: $thumbs) { Label(Copy.thumbs, systemImage: "photo") }
            Toggle(isOn: $swipe) { Label(Copy.swipe, systemImage: "hand.draw") }
            Toggle(isOn: $haptic) { Label(Copy.haptic, systemImage: "waveform.path") }
            Toggle(isOn: $length) { Label(Copy.length, systemImage: "clock") }
            Button { picker = true } label: { Label(Copy.add, systemImage: "icloud.and.arrow.down") }
                .disabled(player.importing)
            Button { player.reload(); reloaded = true } label: {
                Label(Copy.reload, systemImage: reloaded ? "checkmark.circle" : "arrow.clockwise.circle")
            }.disabled(player.importing || player.songs.isEmpty)
            Button(role: .destructive) { reset = true } label: { Label(Copy.reset, systemImage: "trash") }
                .disabled(player.importing || player.songs.isEmpty)
                .confirmationDialog(Copy.resetInfo, isPresented: $reset, titleVisibility: .visible) {
                    Button(Copy.reset, role: .destructive) { player.resetLibrary() }
                }
        }
        .settingsStyle(Copy.library)
        .fileImporter(isPresented: $picker, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            do {
                let urls = try result.get()
                Task { await player.add(urls) }
            } catch { player.failure = Copy.failed }
        }
    }
}

struct PrivacySettings: View {
    @Environment(Player.self) private var player
    @AppStorage("keep") private var keep = true
    @AppStorage("history") private var history = Data()
    @AppStorage("privateMode") private var privateMode = false
    @AppStorage("privateProfile") private var privateProfile = false
    @AppStorage("disableActivity") private var disableActivity = false
    @State private var clearing = false
    @State private var clearRecent = false
    var body: some View {
        List {
            Section {
                Toggle(isOn: $privateProfile) { Label(Copy.privateProfile, systemImage: "lock") }
            } footer: { Text(Copy.hideInfo) }
            Section {
                Toggle(isOn: $privateMode) { Label(Copy.privateMode, systemImage: "shield") }
            } footer: { Text(Copy.privateInfo) }
            Section {
                Toggle(isOn: Binding(get: { !disableActivity }, set: { disableActivity = !$0 })) {
                    Label(Copy.activity, systemImage: "headphones")
                }.disabled(privateMode)
                Toggle(isOn: $keep) { Label(Copy.keep, systemImage: "magnifyingglass") }.disabled(privateMode)
            }
            NavigationLink {
                List(player.songs.filter { $0.blocked == true }) { song in
                    HStack {
                        SongLabel(song: song)
                        Button(Copy.unblock) { player.block(song, enabled: false) }
                    }
                }.settingsStyle(Copy.blocked)
            } label: { Label(Copy.blocked, systemImage: "eye.slash") }
            Button { clearRecent = true } label: { Label(Copy.clearListening, systemImage: "trash") }
                .disabled(player.recent.isEmpty)
                .confirmationDialog(Copy.clearListening, isPresented: $clearRecent) {
                    Button(Copy.clearListening, role: .destructive) { player.recent = [] }
                }
            Button { clearing = true } label: { Label(Copy.clear, systemImage: "clock.arrow.circlepath") }
                .disabled(history.isEmpty)
                .confirmationDialog(Copy.clear, isPresented: $clearing) {
                    Button(Copy.clear, role: .destructive) { history = Data() }
                }
            Text(Copy.privacyNote).foregroundStyle(.secondary)
        }.settingsStyle(Copy.privacy)
    }
}
