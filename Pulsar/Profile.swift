import SwiftUI
import PhotosUI

struct ProfileActions: View {
    @State private var help = false
    var body: some View {
        HStack {
            Button { help = true } label: { Image(systemName: "questionmark.circle") }.accessibilityLabel(Copy.help)
            NavigationLink { Preferences() } label: {
                Image(systemName: "gearshape").frame(width: 44, height: 44)
            }.accessibilityLabel(Copy.settings)
        }.font(.title2).sheet(isPresented: $help) { Welcome() }
    }
}

struct Profile: View {
    @AppStorage("name") private var name = ""
    @AppStorage("username") private var username = ""
    @Environment(Player.self) private var player
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack(spacing: 18) {
                    NavigationLink { IdentitySettings() } label: {
                        Avatar(size: 82)
                        VStack(alignment: .leading, spacing: 5) {
                            if name.isEmpty { Text(Copy.name).font(.heading(21)) }
                            else { Text(name).font(.heading(21)) }
                            if username.isEmpty { Text(Copy.username).foregroundStyle(.secondary) }
                            else { Text("@" + username).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }.foregroundStyle(.primary)
                }
                HStack {
                    metric(player.songs.count, Copy.songs)
                    metric(Set(player.songs.map(\.album).filter { !$0.isEmpty }).count, Copy.albums)
                    metric(Set(player.songs.map(\.artist).filter { !$0.isEmpty }).count, Copy.artists)
                }.padding(.vertical, 18).background(.quaternary, in: .rect(cornerRadius: 16))
                NavigationLink { Preferences() } label: {
                    Label(Copy.settings, systemImage: "gearshape")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                Divider()
                Text(Copy.favorites).font(.heading()).frame(maxWidth: .infinity, alignment: .leading)
            }.padding(22)
            Rows(songs: player.songs.filter(\.liked))
        }
    }
    private func metric(_ value: Int, _ label: LocalizedStringKey) -> some View {
        VStack {
            Text(value.formatted()).font(.heading(21))
            Text(label).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

extension Color {
    init(rgb: Int) {
        self.init(red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255,
                  blue: Double(rgb & 255) / 255)
    }
}

struct ThemeSettings: View {
    @AppStorage("theme") private var theme = 0
    @AppStorage("filled") private var filled = false
    @AppStorage("customTint") private var customTint = false
    @AppStorage("tintRGB") private var tintRGB = 0xED244B
    @State private var icon = UIApplication.shared.alternateIconName ?? ""
    @State private var error = ""
    var body: some View {
        List {
            Picker(Copy.background, selection: $theme) {
                Text(Copy.auto).tag(0)
                Text(Copy.light).tag(1)
                Text(Copy.dark).tag(2)
            }
            Section(Copy.icons) {
                Toggle(Copy.filled, isOn: $filled)
                if UIApplication.shared.supportsAlternateIcons {
                    Picker(Copy.icon, selection: $icon) {
                        Text(verbatim: "Pulsar").tag("")
                        Text(verbatim: "Solar").tag("Solar")
                    }.onChange(of: icon) { _, value in
                        guard (UIApplication.shared.alternateIconName ?? "") != value else { return }
                        Task {
                            do { try await UIApplication.shared.setAlternateIconName(value.isEmpty ? nil : value) }
                            catch {
                                self.error = error.localizedDescription
                                icon = UIApplication.shared.alternateIconName ?? ""
                            }
                        }
                    }
                    if !error.isEmpty { Text(error) }
                }
            }
            Section(Copy.theme) {
                ForEach(Palette.allCases, id: \.self) { preset in
                    Button {
                        customTint = preset != .pulsar
                        tintRGB = preset.value
                    } label: {
                        HStack(spacing: 16) {
                            Image(systemName: preset.symbol).foregroundStyle(Color(rgb: preset.value)).frame(width: 26)
                            Text(preset.rawValue).foregroundStyle(.primary)
                            Spacer()
                            if customTint ? preset != .pulsar && tintRGB == preset.value : preset == .pulsar {
                                Image(systemName: "checkmark").bold()
                            }
                        }.frame(minHeight: 44)
                    }
                }
            }
            Section(Copy.personal) {
                Toggle(Copy.color, isOn: $customTint)
                if customTint {
                    ColorPicker(Copy.color, selection: Binding(get: {
                        Color(rgb: tintRGB)
                    }, set: { color in
                        var red: CGFloat = 0
                        var green: CGFloat = 0
                        var blue: CGFloat = 0
                        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil) else { return }
                        func byte(_ value: CGFloat) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
                        tintRGB = (byte(red) << 16) | (byte(green) << 8) | byte(blue)
                    }), supportsOpacity: false)
                }
            }
        }.settingsStyle(Copy.theme)
    }
}

enum Palette: String, CaseIterable {
    case pulsar = "Pulsar", aqua = "Aqua", sol = "Sol", luna = "Luna", forest = "Terra"
    case blue = "Azur", rose = "Aphrodite", vibes = "Vibes", fire = "Flame", gold = "Oro", magenta = "Magenta"

    var value: Int { style.0 }
    var symbol: String { style.1 }
    private var style: (Int, String) {
        switch self {
        case .pulsar: (0xEF3457, "waveform")
        case .aqua: (0x02B5D9, "drop.fill")
        case .sol: (0xFF9500, "sun.max.fill")
        case .luna: (0x8585FE, "moon.stars.fill")
        case .forest: (0x36AE57, "leaf.fill")
        case .blue: (0x3280FF, "water.waves")
        case .rose: (0xFF478F, "heart.fill")
        case .vibes: (0xAF52DE, "sparkles")
        case .fire: (0xFF4934, "flame.fill")
        case .gold: (0xDAA520, "trophy.fill")
        case .magenta: (0xDC2DB2, "camera.macro")
        }
    }
}

extension View {
    func settingsStyle(_ title: LocalizedStringKey) -> some View {
        self.listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 58)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
    }
}

struct Preferences: View {
    @AppStorage("language") private var language = ""
    @AppStorage("automatic") private var automatic = true
    @AppStorage("motion") private var motion = false
    @AppStorage("solid") private var solid = false
    @AppStorage("large") private var large = false
    @AppStorage("contrast") private var contrast = false

    var body: some View {
        List {
            NavigationLink { IdentitySettings() } label: {
                HStack(spacing: 16) {
                    Avatar(size: 55)
                    Text(Copy.profile).font(.heading(20))
                }.padding(.vertical, 8)
            }
            NavigationLink { ThemeSettings() } label: { Label(Copy.theme, systemImage: "paintpalette") }
            NavigationLink { PlaybackSettings() } label: { Label(Copy.reader, systemImage: "play.square") }
            NavigationLink { LibrarySettings() } label: { Label(Copy.library, systemImage: "music.note.list") }
            NavigationLink { PrivacySettings() } label: { Label(Copy.privacy, systemImage: "lock") }
            NavigationLink {
                List {
                    Toggle(isOn: $large) { Label(Copy.large, systemImage: "plus.magnifyingglass") }
                    Toggle(isOn: $contrast) { Label(Copy.contrast, systemImage: "circle.lefthalf.filled") }
                    Toggle(isOn: $motion) { Label(Copy.motion, systemImage: "figure.walk") }
                    Toggle(isOn: $solid) { Label(Copy.removeGlass, systemImage: "square.on.square") }
                }.settingsStyle(Copy.access)
            } label: { Label(Copy.access, systemImage: "accessibility") }
            NavigationLink {
                List {
                    Toggle(Copy.update, isOn: $automatic)
                    NavigationLink { SourceSettings() } label: { Text(Copy.sources) }
                }.settingsStyle(Copy.news)
            } label: { Label(Copy.news, systemImage: "newspaper") }
            Picker(selection: $language) {
                Text(Copy.auto).tag("")
                ForEach(["fr", "en", "pt", "es", "it", "de", "nl", "sv"], id: \.self) { code in
                    let locale = Locale(identifier: code)
                    Text((locale.localizedString(forLanguageCode: code) ?? code).capitalized(with: locale)).tag(code)
                }
            } label: { Label(Copy.language, systemImage: "globe") }
        }.settingsStyle(Copy.settings)
    }
}

struct Avatar: View {
    let size: CGFloat
    @AppStorage("avatar") private var photo = Data()
    @AppStorage("name") private var name = ""
    var body: some View {
        ZStack {
            if let image = UIImage(data: photo) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [.orange, .pink, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(String((name.isEmpty ? "P" : name).prefix(1)).uppercased())
                    .font(.heading(size * 0.4)).foregroundStyle(.white)
            }
        }.frame(width: size, height: size).clipShape(Circle())
    }
}

struct IdentitySettings: View {
    @AppStorage("avatar") private var photo = Data()
    @AppStorage("name") private var name = ""
    @AppStorage("username") private var username = ""
    @AppStorage("email") private var email = ""
    @AppStorage("first") private var first = ""
    @AppStorage("last") private var last = ""
    @AppStorage("birthday") private var birthday = 0.0
    @State private var selected: PhotosPickerItem?
    @State private var failed = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PhotosPicker(selection: $selected, matching: .images) {
                    VStack(spacing: 14) {
                        Avatar(size: 134)
                        Text(Copy.editAvatar).textCase(.uppercase).tracking(1).font(.caption.bold())
                    }.frame(maxWidth: .infinity).padding(.vertical, 18)
                }.task(id: selected) {
                    guard let selected else { return }
                    guard let data = try? await selected.loadTransferable(type: Data.self),
                          let image = UIImage(data: data),
                          let preview = await image.byPreparingThumbnail(ofSize: CGSize(width: 480, height: 480)),
                          let jpeg = preview.jpegData(compressionQuality: 0.85) else {
                        if !Task.isCancelled { failed = true }
                        return
                    }
                    if !Task.isCancelled { photo = jpeg }
                }
                if !photo.isEmpty {
                    Button(Copy.clearPhoto, role: .destructive) { photo = Data(); selected = nil }.frame(maxWidth: .infinity)
                }
                field(Copy.email, "envelope.fill", $email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                field(Copy.first, "person.fill", $first)
                field(Copy.last, "person.fill", $last)
                field(Copy.name, "person.text.rectangle", $name)
                field(Copy.username, "at", $username).textInputAutocapitalization(.never)
                Text(Copy.about).font(.heading(19)).padding(.top)
                Text(Copy.local).foregroundStyle(.secondary)
                Toggle(Copy.birthday, isOn: Binding(get: { birthday != 0 }, set: { birthday = $0 ? Date.now.timeIntervalSince1970 : 0 }))
                if birthday != 0 {
                    DatePicker(Copy.birthday, selection: Binding(get: { Date(timeIntervalSince1970: birthday) }, set: { birthday = $0.timeIntervalSince1970 }), in: ...Date.now, displayedComponents: .date)
                }
            }.padding(20)
        }.navigationTitle(Copy.profile).navigationBarTitleDisplayMode(.inline)
        .alert(Copy.failed, isPresented: $failed) {}
    }
    private func field(_ title: LocalizedStringKey, _ symbol: String, _ value: Binding<String>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 24)
            TextField(title, text: value).autocorrectionDisabled()
        }.padding(16).background(.quaternary, in: .rect(cornerRadius: 13))
    }
}
