import SwiftUI
import AVKit
import AVFoundation

struct PlayButton: View {
    @Environment(Player.self) private var player
    var large = false
    var body: some View {
        Button { player.toggle() } label: {
            Image(systemName: player.playing ? "pause.fill" : "play.fill")
                .font(large ? .title : .title3)
                .frame(width: large ? 76 : 44, height: large ? 76 : 44)
                .foregroundStyle(large ? Color(uiColor: .systemBackground) : Color.primary)
                .background(large ? Color.primary : .clear, in: Circle())
        }.accessibilityLabel(player.playing ? Copy.pause : Copy.play)
    }
}

struct NowPlaying: View {
    @AppStorage("artwork") private var artwork = true
    @AppStorage("lyrics") private var lyrics = false
    @State private var words = ""
    @AppStorage("large") private var large = false
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        if let song = player.current {
            ScrollView {
                VStack(spacing: 24) {
                    HStack {
                        Button { dismiss() } label: { Image(systemName: "chevron.down").frame(width: 44, height: 44) }
                            .accessibilityLabel(Copy.close)
                        Spacer()
                        Text(Copy.playing).font(.heading(17))
                        Spacer()
                        ShareLink(item: song.url) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }
                            .accessibilityLabel(Copy.share)
                    }
                    if artwork {
                        Sleeve(song: song).clipShape(.rect(cornerRadius: 18))
                        .shadow(color: .black.opacity(0.13), radius: 16, y: 10)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(song.title).font(.heading(26)).lineLimit(2)
                        if song.artist.isEmpty { Text(Copy.artist).foregroundStyle(.secondary) }
                        else { Text(song.artist).foregroundStyle(.secondary) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Scrubber().id(song.id)
                    HStack {
                        Button { player.shuffle.toggle() } label: {
                            Image(systemName: "shuffle").foregroundStyle(player.shuffle ? Color.red : Color.primary)
                        }.accessibilityLabel(Copy.shuffle)
                        Spacer()
                        Button { player.step(-1) } label: { Image(systemName: "backward.end.fill") }.accessibilityLabel(Copy.previous)
                        Spacer()
                        PlayButton(large: true)
                        Spacer()
                        Button { player.step(1) } label: { Image(systemName: "forward.end.fill") }.accessibilityLabel(Copy.next)
                        Spacer()
                        Button { player.looping.toggle() } label: {
                            Image(systemName: player.looping ? "repeat.1" : "repeat").foregroundStyle(player.looping ? Color.red : Color.primary)
                        }.accessibilityLabel(Copy.loop)
                    }.font(large ? .title : .title2)
                    HStack {
                        OutputPicker().frame(width: 42, height: 42).accessibilityLabel(Copy.output)
                        Text(player.output).lineLimit(1).padding(.trailing, 16)
                    }.glassEffect()
                    if lyrics && !words.isEmpty {
                        DisclosureGroup { Text(words).padding(.vertical).textSelection(.enabled) } label: { Text(Copy.lyrics) }
                    }
                }.padding(.horizontal, 26).padding(.bottom).frame(maxWidth: 480)
            }
            .task(id: song.id) {
                words = ""
                if lyrics, let text = try? await AVURLAsset(url: song.url).load(.lyrics), !Task.isCancelled { words = text }
            }
            .alert(player.failure ?? Copy.error, isPresented: Binding(get: { player.failure != nil }, set: { if !$0 { player.failure = nil } })) {}
        }
    }
}

struct Scrubber: View {
    @Environment(Player.self) private var player
    @State private var seeking: Double?
    private func time(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            VStack(spacing: 0) {
                Slider(value: Binding(get: { seeking ?? player.position }, set: { seeking = $0 }),
                       in: 0...max(0.01, player.duration)) { active in
                    if !active, let seeking { player.seek(seeking); self.seeking = nil }
                }.tint(.red)
                HStack {
                    Text(time(seeking ?? player.position))
                    Spacer()
                    Text(time(player.duration))
                }.monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }
}

struct OutputPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .label
        picker.activeTintColor = .systemRed
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
