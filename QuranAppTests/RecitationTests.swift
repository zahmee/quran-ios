import Foundation
import Testing
@testable import QuranApp

struct RepeatPlanTests {
    // Al-Fatihah timings from the Android tests.
    let fatihah = SurahTiming(surah: 1, ayahs: [
        AyahTiming(ayah: 1, startMs: 6420, endMs: 11120), AyahTiming(ayah: 2, startMs: 11120, endMs: 17640),
        AyahTiming(ayah: 3, startMs: 17640, endMs: 21280), AyahTiming(ayah: 4, startMs: 21280, endMs: 26000),
        AyahTiming(ayah: 5, startMs: 26000, endMs: 32000), AyahTiming(ayah: 6, startMs: 32000, endMs: 38000),
        AyahTiming(ayah: 7, startMs: 38000, endMs: 51200),
    ])

    @Test func fatihahSevenTimes() {
        let clips = RepeatPlanner.clips(RepeatPlan(surah: 1, fromAyah: 1, toAyah: 7, ayahTimes: 7, rangeTimes: 1), timing: fatihah, reciterId: 1)
        #expect(clips.count == 49)
        #expect(clips.prefix(14).map(\.ayah) == Array(repeating: 1, count: 7) + Array(repeating: 2, count: 7))
        #expect(clips.prefix(7).map(\.ayahPass) == Array(1...7))
        #expect(clips.first?.startMs == 6420)
        #expect(clips.last?.endMs == 51200)
    }

    @Test func singleAyahClip() {
        let clips = RepeatPlanner.clips(.single(AyahRef(surah: 1, ayah: 3)), timing: fatihah, reciterId: 1)
        #expect(clips.count == 1)
        #expect(clips[0].startMs == 17640 && clips[0].endMs == 21280)
    }

    @Test func passageRepeatsAfterAyahRepetitions() {
        let clips = RepeatPlanner.clips(RepeatPlan(surah: 1, fromAyah: 2, toAyah: 3, ayahTimes: 2, rangeTimes: 3), timing: fatihah, reciterId: 1)
        #expect(clips.map(\.ayah) == [2, 2, 3, 3, 2, 2, 3, 3, 2, 2, 3, 3])
        #expect(clips.map(\.rangePass) == [1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3])
    }

    @Test func endlessIsOnePass() {
        let plan = RepeatPlan(surah: 1, fromAyah: 2, toAyah: 4, ayahTimes: 2, rangeTimes: RepeatPlan.endless)
        #expect(RepeatPlanner.clips(plan, timing: fatihah, reciterId: 1).count == 6)
        #expect(plan.clipCount == 6)
    }

    @Test func nextAndPreviousSkipRepetitions() {
        let clips = RepeatPlanner.clips(RepeatPlan(surah: 1, fromAyah: 1, toAyah: 3, ayahTimes: 3, rangeTimes: 2), timing: fatihah, reciterId: 1)
        #expect(RepeatPlanner.nextAyahStart(clips, 1) == 3)
        #expect(RepeatPlanner.nextAyahStart(clips, 7) == 9)
        #expect(RepeatPlanner.nextAyahStart(clips, 17) == nil)
        #expect(RepeatPlanner.previousAyahStart(clips, 4) == 0)
        #expect(RepeatPlanner.previousAyahStart(clips, 2) == 0)
        #expect(RepeatPlanner.previousAyahStart(clips, 10) == 6)
    }

    @Test func tooManyClipsRefused() {
        let plan = RepeatPlan(surah: 2, fromAyah: 1, toAyah: 286, ayahTimes: 20, rangeTimes: 1)
        #expect(plan.clipCount > RepeatPlan.maxClips)
    }
}

struct TimingTests {
    @Test func parsesAndLooksUp() throws {
        let json = #"[{"ayah":0,"start_time":0,"end_time":6420},{"ayah":1,"start_time":6420,"end_time":11120},{"ayah":2,"start_time":11120,"end_time":17640}]"#
        let t = try RecitationData.parseTiming(Data(json.utf8), surah: 1)
        #expect(t.ayahAt(100) == nil)
        #expect(t.ayahAt(6420) == 1)
        #expect(t.ayahAt(11119) == 1)
        #expect(t.ayahAt(99_999) == 2)
        #expect(t.startOf(1) == 0)
        #expect(t.startOf(2) == 11120)
    }

    @Test func rejectsAyahlessTable() {
        #expect(throws: (any Error).self) { try RecitationData.parseTiming(Data(#"[{"ayah":0,"start_time":0,"end_time":5}]"#.utf8), surah: 1) }
    }

    @Test func parsesReciters() {
        let json = #"[{"id":123,"name":" مشاري العفاسي ","rewaya":"حفص عن عاصم","folder_url":"https://cdn.mp3quran.net/audio/alafasy/r1","soar_count":114},{"id":0,"name":"x","folder_url":"https://a/"},{"id":5,"name":"y","folder_url":"http://a/"}]"#
        let r = RecitationData.parseReciters(Data(json.utf8))
        #expect(r.count == 1)
        #expect(r[0].name == "مشاري العفاسي")
        #expect(r[0].surahURL(2).absoluteString == "https://cdn.mp3quran.net/audio/alafasy/r1/002.mp3")
        #expect(!RecitationData.hidden.contains(RecitationData.defaultReciterId))
    }

    @MainActor @Test func speedLabels() {
        #expect(RecitationController.formatSpeed(1) == "١×")
        #expect(RecitationController.formatSpeed(1.25) == "١٫٢٥×")
        #expect(RecitationController.formatSpeed(0.5) == "٠٫٥×")
    }
}

struct InkOwnershipTests {
    @Test func blobGoesWholeToItsAyah() {
        // 6×6 strip: a vertical stroke (x=1) mostly in ayah 0's band, a dot (x=4,y=5) in the gap below ayah 1.
        var ink = [Bool](repeating: false, count: 36)
        for y in 0..<4 { ink[y * 6 + 1] = true }
        ink[5 * 6 + 4] = true
        let rects = [InkRect(owner: 0, x: 0, y: 0, w: 3, h: 3), InkRect(owner: 1, x: 3, y: 0, w: 3, h: 4)]
        let keep0 = InkOwnership.keepMask(ink: ink, width: 6, height: 6, top: 0, rects: rects, keep: [0])
        #expect(keep0[3 * 6 + 1])          // the stroke's tail outside the band still belongs to ayah 0
        #expect(!keep0[5 * 6 + 4])         // the dot is ayah 1's
        let keep1 = InkOwnership.keepMask(ink: ink, width: 6, height: 6, top: 0, rects: rects, keep: [1])
        #expect(keep1[5 * 6 + 4])
    }
}
