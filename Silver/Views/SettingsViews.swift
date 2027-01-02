import SwiftUI

struct PlaybackSettingsView: View {
    @EnvironmentObject private var settings: SettingsStore

    private static let languages: [(code: String, name: String)] = Locale.isoLanguageCodes
        .filter { $0.count == 2 }
        .compactMap { code in Locale.current.localizedString(forLanguageCode: code).map { (code, $0) } }
        .sorted { $0.name < $1.name }

    var body: some View {
        Form {
            Section {
                Picker("Resolution", selection: $settings.values.playback.resolution) {
                    Text("Auto").tag(0)
                    ForEach(PlaybackSettings.resolutions, id: \.self) { Text(verbatim: "\($0)p").tag($0) }
                }
            } header: { Text("Video") } footer: {
                Text("Videos without this resolution use the closest lower one. The player's own menu changes only the video you are watching.")
            }
            Section {
                Picker("Skip by", selection: $settings.values.playback.skipSeconds) {
                    ForEach(PlaybackSettings.skips, id: \.self) { Text("\($0) seconds").tag($0) }
                }
            } footer: {
                #if os(iOS)
                Text("Double-tap the left or right side of the video to skip. Each further tap skips again.")
                #else
                Text("Applies to the player's skip buttons and the J and L keys.")
                #endif
            }
            #if os(macOS)
            Section {
                Picker("Full screen", selection: $settings.values.playback.fillsScreenInPlace) {
                    Text("In its own space").tag(false)
                    Text("In place").tag(true)
                }
                .accessibilityIdentifier("full-screen-setting")
            } footer: {
                Text("In place covers the screen at once, without the slide to another space. The window's green button always uses its own space.")
            }
            #endif
            #if os(iOS)
            Section {
                Picker("When leaving the app", selection: $settings.values.playback.whenLeaving) {
                    ForEach(PlaybackSettings.Leaving.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Applies to a playing video when you close the app or lock the phone. Picture in Picture can also be started from the player.")
            }
            #endif
            Section {
                Toggle("Show dislikes", isOn: $settings.values.playback.showsDislikes)
            } footer: {
                Text("Counts come from Return YouTube Dislike (returnyoutubedislike.com), which receives the ID of each video you open.")
            }
            Section {
                Toggle("Captions on", isOn: $settings.values.captions.isOn)
                Picker("Language", selection: $settings.values.captions.language) {
                    Text("Same as \(Platform.deviceName)").tag("")
                    ForEach(Self.languages, id: \.code) { Text($0.name).tag($0.code) }
                }
                Toggle("Use automatic captions", isOn: $settings.values.captions.allowsAutomatic)
                Toggle("Translate if unavailable", isOn: $settings.values.captions.translates)
            } header: { Text("Captions") } footer: {
                Text("These take effect from the next video.")
            }
            Section("Caption appearance") {
                Picker("Size", selection: $settings.values.captions.size) {
                    ForEach(-1...3, id: \.self) { Text(["Small", "Normal", "Large", "Larger", "Largest"][$0 + 1]).tag($0) }
                }
                Picker("Background", selection: $settings.values.captions.background) {
                    ForEach(CaptionSettings.Background.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                Picker("Color", selection: $settings.values.captions.color) {
                    ForEach(CaptionSettings.Color.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
            }
        }
        .navigationTitle("Playback and captions")
        .inlineTitle()
    }
}

struct SponsorBlockSettingsView: View {
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        let options = $settings.values.sponsorBlock
        Form {
            Section { Toggle("Use SponsorBlock", isOn: options.isEnabled) }
            Group {
                Section {
                    ForEach(SegmentCategory.allCases) { category in
                        NavigationLink { CategorySettingsView(category: category) } label: { row(category) }
                    }
                } header: { Text("Categories") }
                Section("Skipping") {
                    Toggle("Skip every segment in music videos", isOn: options.skipsAllOnMusicVideos)
                    Toggle("Allow muting instead of skipping", isOn: options.allowsMuting)
                    Toggle("Ask first if the whole video is labeled", isOn: options.asksOnFullVideos)
                    Stepper(value: options.minimumDuration, in: 0...60, step: 1) {
                        Text("Ignore segments under \(Int(settings.values.sponsorBlock.minimumDuration)) s")
                    }
                }
                Section("Labels") {
                    Toggle("Label videos that are entirely one category", isOn: options.showsFullVideoLabels)
                    Toggle("Show labels on thumbnails", isOn: options.showsLabelsOnThumbnails)
                        .disabled(!settings.values.sponsorBlock.showsFullVideoLabels)
                }
                Section("Notices") {
                    Toggle("Show notice after skipping", isOn: options.showsNotice)
                    Toggle("Show notice before a segment", isOn: options.showsUpcomingNotice)
                    Picker("Appearance", selection: options.noticeStyle) {
                        ForEach(SponsorBlockSettings.NoticeStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Stepper(value: options.noticeDuration, in: 1...30, step: 1) {
                        Text("Show for \(Int(settings.values.sponsorBlock.noticeDuration)) s")
                    }
                    Toggle("Play a sound when skipping", isOn: options.playsSound)
                }
                Section("Player") {
                    Toggle("Keep the skip to highlight button", isOn: options.keepsHighlightButton)
                    Toggle("Show time with segments removed", isOn: options.showsTimeWithoutSegments)
                    Toggle("Show the current segment's name", isOn: options.showsSegmentName)
                }
                DisabledChannels(channels: options.disabledChannels, feature: "SponsorBlock")
                Section {
                    Toggle("Count my skips", isOn: options.countsSkips)
                    ServerField(title: "Server", address: options.server,
                                standard: SponsorBlockSettings.defaultServer)
                } header: { Text("Server") } footer: {
                    Text("Counting tells people how much their submitted segments helped. Only the segment's ID is sent.")
                }
            }
            .disabled(!settings.values.sponsorBlock.isEnabled)
            Section {
                ResetButton { settings.values.sponsorBlock = SponsorBlockSettings() }
            } footer: {
                Text("Uses SponsorBlock data from sponsor.ajay.app, licensed under CC BY-NC-SA 4.0.")
            }
        }
        .navigationTitle("SponsorBlock")
        .inlineTitle()
    }

    private func row(_ category: SegmentCategory) -> some View {
        HStack {
            Circle().fill(settings.color(category)).frame(width: 14, height: 14)
            Text(category.title)
            Spacer()
            Text(settings.values.sponsorBlock[category].behavior.title(for: category))
                .font(.footnote).foregroundColor(.secondary)
        }
    }
}

private struct CategorySettingsView: View {
    let category: SegmentCategory
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        Form {
            Section {
                Picker("When found", selection: $settings.values.sponsorBlock[category].behavior) {
                    ForEach(category.behaviors, id: \.self) { Text($0.title(for: category)).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: { Text(category.summary) }
            Section {
                ColorPicker("Color", selection: Binding(
                    get: { settings.color(category) },
                    set: { settings.values.sponsorBlock[category].color = $0.hex }), supportsOpacity: false)
                Button("Use the standard color") {
                    settings.values.sponsorBlock[category].color = category.defaultColor
                }
                .disabled(settings.values.sponsorBlock[category].color == category.defaultColor)
            }
        }
        .navigationTitle(category.title)
        .inlineTitle()
    }
}

struct DeArrowSettingsView: View {
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        let options = $settings.values.deArrow
        let values = settings.values.deArrow
        Form {
            Section { Toggle("Use DeArrow", isOn: options.isEnabled) }
            Group {
                Section {
                    Toggle("Replace titles", isOn: options.replacesTitles)
                    Toggle("Replace thumbnails", isOn: options.replacesThumbnails)
                    Toggle("Show originals by default", isOn: options.defaultsToOriginal)
                    Toggle("Hide details while loading", isOn: options.hidesWhileLoading)
                } footer: {
                    Text("Switch any one video between versions from its ⋯ menu.")
                }
                Section("Titles") {
                    Toggle("Use community titles", isOn: options.usesCommunityTitles)
                    Picker("Format", selection: options.titleFormat) {
                        ForEach(DeArrowSettings.TitleFormat.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle("Format original titles", isOn: options.formatsOriginalTitles)
                    Toggle("Format community titles", isOn: options.formatsCommunityTitles)
                    Toggle("Remove emoji", isOn: options.removesEmoji)
                    Toggle("Capitalize words in non-English titles", isOn: options.capitalizesOtherLanguages)
                    Stepper("Up to \(values.titleLines) lines", value: options.titleLines, in: 1...6)
                }
                .disabled(!values.replacesTitles)
                Section {
                    Picker("When none was submitted", selection: options.fallback) {
                        ForEach(DeArrowSettings.Fallback.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if values.fallback == .automatic {
                        Picker("Taken from", selection: options.fallbackMoment) {
                            ForEach(DeArrowSettings.Moment.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    }
                    Toggle("Channel picture for upcoming videos", isOn: options.showsAvatarOnUpcoming)
                    VStack(alignment: .leading) {
                        Text("Color saturation: \(Int(values.saturation))%")
                        Slider(value: options.saturation, in: 0...100, step: 5)
                            .accessibilityLabel("Color saturation")
                    }
                } header: { Text("Thumbnails") } footer: {
                    Text("New thumbnails come from DeArrow's image server, which receives the video's ID. Title lookups send only part of a hash.")
                }
                .disabled(!values.replacesThumbnails)
                Section("Switch button") {
                    Toggle("Show it in lists", isOn: options.showsSwapButtonInLists)
                    Toggle("Include reformatted titles", isOn: options.showsSwapButtonForFormatted)
                }
                Section {
                    Toggle("Casual mode", isOn: options.casualMode)
                    if values.casualMode {
                        ForEach(DeArrowSettings.casualCategories, id: \.self) { id in
                            let votes = values.casualVotes[id] ?? 0
                            Stepper(value: Binding(get: { votes }, set: { settings.values.deArrow.casualVotes[id] = $0 }),
                                    in: 0...20) {
                                Text(id.capitalized + ": " + (votes == 0 ? "off" : "\(votes) votes"))
                            }
                        }
                    }
                } footer: {
                    Text("Keeps original titles that enough people voted to be funny, creative and so on.")
                }
                DisabledChannels(channels: options.disabledChannels, feature: "DeArrow")
                Section("Servers") {
                    ServerField(title: "Data", address: options.server,
                                standard: SponsorBlockSettings.defaultServer)
                    ServerField(title: "Thumbnails", address: options.imageServer,
                                standard: DeArrowSettings.defaultImageServer)
                }
            }
            .disabled(!values.isEnabled)
            Section {
                ResetButton { settings.values.deArrow = DeArrowSettings() }
            } footer: {
                Text("Uses DeArrow data from dearrow.ajay.app, licensed under CC BY-NC-SA 4.0.")
            }
        }
        .navigationTitle("DeArrow")
        .inlineTitle()
    }
}

private struct DisabledChannels: View {
    @Binding var channels: [String: String]
    let feature: String

    var body: some View {
        Section {
            ForEach(channels.sorted { $0.value < $1.value }, id: \.key) { id, name in
                HStack {
                    Text(name)
                    Spacer()
                    Button("Remove") { channels[id] = nil }.buttonStyle(.borderless)
                }
            }
        } header: { Text("Turned off for channels") } footer: {
            Text("Turn \(feature) off for a channel from the ⋯ beside its name on the watch screen.")
        }
    }
}

private struct ServerField: View {
    let title: String
    @Binding var address: String
    let standard: String
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            TextField(standard, text: $draft)
                .webAddressField()
                .onSubmit(save)
        }
        .onAppear { draft = address }
        .onChange(of: address) { draft = $0 }
    }

    /// Accepts only a secure web address; anything else goes back.
    private func save() {
        let text = draft.trimmingCharacters(in: CharacterSet(charactersIn: " /"))
        if text.isEmpty { address = standard }
        else if let url = URL(string: text), url.scheme == "https", url.host != nil { address = text }
        draft = address
    }
}

private struct ResetButton: View {
    let action: () -> Void
    @State private var isConfirming = false

    var body: some View {
        Button("Reset to defaults", role: .destructive) { isConfirming = true }
            .confirmationDialog("Reset these settings?", isPresented: $isConfirming, titleVisibility: .visible) {
                Button("Reset", role: .destructive, action: action)
            }
    }
}

struct SyncSettingsView: View {
    @EnvironmentObject private var cloud: CloudSync

    var body: some View {
        Form {
            Section {
                Toggle("Same tabs on all devices", isOn: $cloud.isOn).disabled(cloud.status == .unavailable)
                if cloud.isOn { Text(status).foregroundColor(.secondary) }
            } footer: {
                Text("Keeps open videos, their positions and recently closed ones in your private iCloud storage. Each device needs to use the same Apple Account.")
            }
        }
        .navigationTitle("Tabs on all devices")
        .inlineTitle()
    }

    private var status: String {
        switch cloud.status {
        case .off: return "Off"
        case .unavailable: return "This copy of Silver was built without iCloud."
        case .noAccount: return "Sign in to iCloud in this \(Platform.deviceName)'s settings."
        case .connecting: return "Connecting to iCloud"
        case .upToDate: return "Up to date"
        case .failed(let reason): return "Trying again soon. \(reason)"
        }
    }
}
