import XCTest
@testable import SilverCore

final class SponsorBlockTests: XCTestCase {
    private func segment(
        _ id: String, _ category: SegmentCategory, _ start: Double, _ end: Double,
        _ action: Segment.Action = .skip
    ) -> Segment { Segment(id: id, category: category, action: action, start: start, end: end) }

    private func plan(_ segments: [Segment], channel: String? = nil,
                      _ change: (inout SponsorBlockSettings) -> Void = { _ in }) -> SkipPlan {
        var settings = SponsorBlockSettings()
        change(&settings)
        return SkipPlan(segments, settings: settings, channelID: channel)
    }

    func testParse() throws {
        // Shaped like a live reply, including a category this app does not know.
        let data = Data("""
        [{"videoID":"other","segments":[{"category":"intro","actionType":"skip","segment":[0,6.5],"UUID":"x"}]},
         {"videoID":"me","segments":[
          {"category":"sponsor","actionType":"skip","segment":[30,40.5],"UUID":"b","votes":0,"description":""},
          {"category":"brand_new","actionType":"skip","segment":[1,2],"UUID":"c"},
          {"category":"chapter","actionType":"chapter","segment":[0,30],"UUID":"a","description":"Start"}]}]
        """.utf8)
        let segments = try Segment.parse(data, videoID: "me")
        XCTAssertEqual(segments.map(\.id), ["a", "b"])
        XCTAssertEqual(segments.map(\.title), ["Start", "Sponsor"])
        XCTAssertEqual(segments[1].end, 40.5)
    }

    func testAutoSkipHappensOnce() {
        let plan = self.plan([segment("a", .sponsor, 10, 20)])
        XCTAssertNil(plan.skip(at: 9.9, except: []))
        XCTAssertEqual(plan.skip(at: 10, except: [])?.to, 20)
        XCTAssertNil(plan.skip(at: 10, except: ["a"]))
        XCTAssertNil(plan.skip(at: 19.9, except: []))
        XCTAssertEqual(plan.upcoming(after: 5, except: [])?.id, "a")
    }

    func testOverlappingSegmentsSkipTogether() {
        let plan = self.plan([segment("a", .sponsor, 10, 20), segment("b", .sponsor, 18, 30),
                              segment("c", .sponsor, 31, 40)])
        XCTAssertEqual(plan.skip(at: 10, except: [])?.to, 30)
    }

    func testBehaviors() {
        let intro = segment("a", .intro, 0, 10)
        XCTAssertTrue(plan([intro]).segments.isEmpty, "Off by default, as in the extension")
        let shown = plan([intro]) { $0[.intro].behavior = .show }
        XCTAssertEqual(shown.segments.count, 1)
        XCTAssertNil(shown.skip(at: 1, except: []))
        XCTAssertNil(shown.offer(at: 1))
        XCTAssertEqual(plan([intro]) { $0[.intro].behavior = .ask }.offer(at: 1)?.id, "a")
    }

    func testWaysToTurnSkippingOff() {
        let sponsor = segment("a", .sponsor, 10, 12)
        XCTAssertTrue(plan([sponsor]) { $0.isEnabled = false }.segments.isEmpty)
        XCTAssertTrue(plan([sponsor]) { $0.minimumDuration = 3 }.segments.isEmpty)
        XCTAssertTrue(plan([sponsor], channel: "UC1") { $0.disabledChannels = ["UC1": "One"] }.segments.isEmpty)
        XCTAssertFalse(plan([sponsor], channel: "UC2") { $0.disabledChannels = ["UC1": "One"] }.segments.isEmpty)
    }

    func testFullVideoLabel() {
        let segments = [segment("f", .sponsor, 0, 0, .full), segment("a", .sponsor, 10, 20)]
        XCTAssertEqual(plan(segments).label, .sponsor)
        XCTAssertEqual(plan(segments).segments.map(\.id), ["a"])
        XCTAssertNil(plan(segments) { $0.asksOnFullVideos = true }.skip(at: 11, except: []))
        XCTAssertNil(plan(segments) { $0.showsFullVideoLabels = false }.label)
    }

    func testMusicVideosMuteAndHighlight() {
        let music = [segment("m", .music, 0, 5), segment("o", .outro, 50, 60)]
        let all = plan(music) {
            $0[.music].behavior = .show; $0[.outro].behavior = .show; $0.skipsAllOnMusicVideos = true
        }
        XCTAssertEqual(all.skip(at: 51, except: [])?.segment.id, "o")
        let mute = segment("q", .sponsor, 5, 8, .mute)
        XCTAssertEqual(plan([mute]).mute(at: 6, except: [])?.id, "q")
        XCTAssertNil(plan([mute]) { $0.allowsMuting = false }.mute(at: 6, except: []))
        let poi = plan([segment("p", .highlight, 42, 42, .poi)])
        XCTAssertTrue(poi.offersHighlight)
        XCTAssertFalse(poi.skipsToHighlight)
    }

    func testDurationCountsOverlapsOnce() {
        let plan = self.plan([segment("a", .sponsor, 10, 30), segment("b", .sponsor, 20, 40)])
        XCTAssertEqual(plan.durationWithoutSegments(100), 70)
        XCTAssertNil(SkipPlan.empty.durationWithoutSegments(100))
    }
}

final class SettingsTests: XCTestCase {
    func testOlderSettingsKeepTheirValuesAndGainNewDefaults() {
        let settings = AppSettings.load(Data("""
        {"playback":{"resolution":720},
         "sponsorBlock":{"categories":{"intro":{"behavior":"auto"}},"disabledChannels":{"UC1":"One"}}}
        """.utf8))
        XCTAssertEqual(settings.playback.resolution, 720)
        XCTAssertEqual(settings.sponsorBlock[.intro].behavior, .auto)
        XCTAssertEqual(settings.sponsorBlock[.intro].color, "#00ffff")
        XCTAssertEqual(settings.sponsorBlock[.sponsor].behavior, .auto)
        XCTAssertEqual(settings.sponsorBlock.disabledChannels, ["UC1": "One"])
        XCTAssertEqual(settings.deArrow, DeArrowSettings())
    }

    func testRoundTripAndDamage() throws {
        var settings = AppSettings()
        settings.deArrow.titleFormat = .sentenceCase
        settings.captions.size = 2
        XCTAssertEqual(AppSettings.load(try JSONEncoder().encode(settings)), settings)
        XCTAssertEqual(AppSettings.load(Data("nonsense".utf8)), AppSettings())
        XCTAssertEqual(AppSettings().playback.resolution, 1080)
    }

    func testPreferredCaptions() {
        let tracks = [CaptionTrack(id: "a", name: "English (auto)", language: "en", isAutomatic: true),
                      CaptionTrack(id: "b", name: "English (UK)", language: "en-GB", isAutomatic: false),
                      CaptionTrack(id: "c", name: "French", language: "fr", isAutomatic: false)]
        func pick(_ phone: String, _ change: (inout CaptionSettings) -> Void = { _ in }) -> String? {
            var settings = CaptionSettings()
            change(&settings)
            return CaptionTrack.preferred(in: tracks, settings: settings, phoneLanguage: phone)
                .map { $0.track.id + ($0.translation ?? "") }
        }
        XCTAssertEqual(pick("en"), "a", "An exact match wins")
        XCTAssertEqual(pick("en") { $0.allowsAutomatic = false }, "b")
        XCTAssertEqual(pick("en") { $0.language = "fr" }, "c")
        XCTAssertNil(pick("de"))
        XCTAssertEqual(pick("de") { $0.translates = true }, "bde")
    }
}

final class DeArrowTests: XCTestCase {
    private let video = Video(id: "v", title: "YOU WON'T BELIEVE THIS 😱", length: "1:40")

    private func branding(_ json: String) throws -> Branding {
        try XCTUnwrap(Branding.parse(Data("{\"v\":\(json)}".utf8))["v"])
    }

    private func face(_ branding: Branding, _ change: (inout DeArrowSettings) -> Void = { _ in }) -> VideoFace {
        var settings = DeArrowSettings()
        change(&settings)
        return VideoFace.deArrowed(video, branding: branding, settings: settings)
    }

    func testUsesTrustedSubmissions() throws {
        let submitted = try branding("""
        {"titles":[{"title":"how a >eBay seller works","original":false,"votes":0,"locked":false}],
         "thumbnails":[{"timestamp":12.5,"original":false,"votes":2,"locked":true}],"randomTime":0.5}
        """)
        XCTAssertEqual(face(submitted).title, "How a eBay Seller Works")
        XCTAssertEqual(face(submitted).picture, .moment(12.5))
        XCTAssertTrue(face(submitted).isReplaced)
        XCTAssertEqual(face(submitted) { $0.usesCommunityTitles = false }.title, "You Won't Believe This")

        let untrusted = try branding("""
        {"titles":[{"title":"x","votes":-1,"locked":false}],"thumbnails":[],"randomTime":0.5}
        """)
        XCTAssertEqual(face(untrusted).title, "You Won't Believe This")
        XCTAssertFalse(face(untrusted).isReplaced)
    }

    func testThumbnailFallbacks() throws {
        let none = try branding(#"{"titles":[],"thumbnails":[],"randomTime":0.5}"#)
        XCTAssertEqual(face(none).picture, .moment(50))
        XCTAssertEqual(face(none) { $0.fallback = .original }.picture, .original)
        XCTAssertEqual(face(none) { $0.fallback = .automatic; $0.fallbackMoment = .end }.picture, .generated(3))
        let original = try branding(#"{"thumbnails":[{"timestamp":null,"original":true,"votes":1}]}"#)
        XCTAssertEqual(face(original).picture, .original)
        guard case .moment(let time) = face(Branding()).picture else { return XCTFail("Expected a moment") }
        XCTAssertTrue((0...90).contains(time))
    }

    func testCasualModeAndOff() throws {
        let voted = try branding("""
        {"titles":[{"title":"Plain","votes":1}],"casualVotes":[{"id":"funny","count":2}]}
        """)
        XCTAssertEqual(face(voted).title, "Plain")
        XCTAssertEqual(face(voted) { $0.casualMode = true }.title, "You Won't Believe This")
        XCTAssertEqual(face(voted) { $0.casualMode = true; $0.casualVotes["funny"] = 3 }.title, "Plain")
        XCTAssertEqual(face(voted) { $0.isEnabled = false }, .original(video))
    }

    func testTitleFormats() {
        func format(_ title: String, _ format: DeArrowSettings.TitleFormat = .titleCase) -> String {
            TitleFormatter.format(title, as: format, removingEmoji: true)
        }
        XCTAssertEqual(format("THE BEST PC FOR GAMING IN 2025!"), "The Best PC for Gaming in 2025!")
        XCTAssertEqual(format("why the iPhone is BAD: a NATO story"), "Why the iPhone Is Bad: A NATO Story")
        XCTAssertEqual(format("(official music video) self-made"), "(Official Music Video) Self-Made")
        XCTAssertEqual(format("I Went To Japan And I'm Never Leaving", .sentenceCase),
                       "I went to japan and I'm never leaving")
        XCTAssertEqual(format("driving across Japan in winter", .sentenceCase), "Driving across Japan in winter")
        XCTAssertEqual(format("Hello There World", .lowerCase), "hello there world")
        XCTAssertEqual(format("Hello There. General Kenobi", .firstLetter), "Hello there. General kenobi")
        XCTAssertEqual(format("SHOUTING stays 🎉 here", .off), "SHOUTING stays here")
        XCTAssertEqual(format("🎉🎉"), "🎉🎉")
        XCTAssertEqual(format("Top 10 #1 moments"), "Top 10 #1 Moments")
    }
}
