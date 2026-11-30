import AVFoundation
import Photos
import SwiftUI

/// Audio clip and video for the share sheet (spec 03 §B5–B6).
@MainActor
@Observable
final class ShareMediaModel {
    enum State: Equatable {
        case idle
        case working(String)
        case ready(URL)
        case failed(String)
    }

    var audio: State = .idle
    var video: State = .idle
    var withOpening = true
    var highlight = true
    var timing: SurahTiming?
    private var audioKey = ""
    private var videoKey = ""
    private var job: Task<Void, Never>?
    private var videoJob: Task<Void, Never>?

    let rec: RecitationController
    init(rec: RecitationController) { self.rec = rec }

    func caption(_ ayahs: [AyahMarker]) -> String {
        var c = "﴿\(ShareText.spanLabel(ayahs))﴾"
        if let r = rec.reciter {
            c += "\nبصوت \(r.name)" + (r.rewaya.isEmpty ? "" : " — \(r.rewaya)")
        }
        c += "\nالتلاوة من mp3quran.net"
        return ShareText.withAppLink(c)
    }

    /// (Re)makes the m4a when the reciter, ayahs or opening choice change.
    func prepareAudio(_ ayahs: [AyahMarker], force: Bool = false) {
        guard let first = ayahs.first, let last = ayahs.last else { return }
        let key = "\(rec.reciter?.id ?? 0)|\(first.verseKey)|\(last.verseKey)|\(withOpening)"
        if key == audioKey, !force, case .ready = audio { return }
        audioKey = key
        job?.cancel()
        videoJob?.cancel()
        video = .idle
        videoKey = ""
        audio = .working("جارٍ تحميل القرّاء…")
        job = Task {
            await rec.loadReciters()
            guard let reciter = rec.reciter else { audio = .failed(RecitationController.listError); return }
            do {
                let t = try await RecitationData.timing(reciter: reciter.id, surah: first.surahNumber)
                timing = t
                guard let range = ClipRange.range(t, from: first.ayahNumber, to: last.ayahNumber,
                                                  withOpening: withOpening && ClipRange.hasOpening(t)) else { throw ClipExportError.noTiming }
                guard range.durationMs <= ClipRange.maxDurationMs else { throw ClipExportError.tooLong }
                audio = .working("جارٍ تجهيز المقطع…")
                let source = try await AudioClipExport.source(reciter: reciter, surah: first.surahNumber) { p in
                    Task { @MainActor in
                        if case .working = self.audio { self.audio = .working("جارٍ تجهيز المقطع \(Arabic.percent(Int(p * 100)))") }
                    }
                }
                let url = try await AudioClipExport.export(source: source, range: range,
                                                           name: AudioClipExport.fileName(ayahs, reciter: reciter.name))
                guard !Task.isCancelled else { return }
                audio = .ready(url)
            } catch let e as ClipExportError {
                audio = .failed(e.message(video: false))
            } catch {
                audio = .failed(ClipExportError.network.message(video: false))
            }
        }
    }

    func prepareVideo(_ ayahs: [AyahMarker], palette: ReadingPalette, pageMarkers: @escaping (Int) -> [AyahMarker]) {
        guard case .ready(let audioURL) = audio, let t = timing, let first = ayahs.first, let last = ayahs.last,
              let range = ClipRange.range(t, from: first.ayahNumber, to: last.ayahNumber, withOpening: withOpening && ClipRange.hasOpening(t))
        else { return }
        let lit = highlight && ayahs.count > 1
        let key = "\(ayahs.map(\.verseKey))|\(palette.id)|\(lit)|\(audioURL.path)"
        if key == videoKey, case .ready = video { return }
        videoKey = key
        let segments = VideoPlan.segments(ayahs, timing: t, range: range, highlight: lit)
        let name = audioURL.deletingPathExtension().lastPathComponent
        video = .working("جارٍ رسم الصور ١ من \(Arabic.digits(segments.count))")
        videoJob?.cancel()
        videoJob = Task {
            var frames: [(CGImage, Int)] = []
            for (i, seg) in segments.enumerated() {
                video = .working("جارٍ رسم الصور \(Arabic.digits(i + 1)) من \(Arabic.digits(segments.count))")
                let onPage = ayahs.filter { $0.page == seg.page }
                let all = pageMarkers(seg.page)
                let frame = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                    guard let text = ShareRenderer.litPiece(page: seg.page, ayahs: onPage, all: all, lit: seg.highlight, palette: palette),
                          let a = onPage.first else { return nil }
                    let labels = ShareRenderer.Labels(title: "سورة \(a.surahNameAr)",
                                                      reference: ShareText.spanLabel(onPage).replacingOccurrences(of: " • الآيات ", with: " ")
                                                          .replacingOccurrences(of: " • الآية ", with: " "),
                                                      detail: "الجزء \(Arabic.digits(a.juz)) • صفحة \(Arabic.digits(a.page))")
                    let card = ShareRenderer.card(text: text, palette: palette, framed: true, labels: labels, header: SurahHeaders.image(surah: a.surahNumber))
                    return VideoExport.frame(card: card, paper: UIColor(palette.paper))
                }.value
                guard !Task.isCancelled else { return }
                guard let frame else { video = .failed(ClipExportError.failed.message(video: true)); return }
                frames.append((frame, seg.durationMs))
            }
            video = .working("جارٍ صنع الفيديو…")
            let target = AudioClipExport.dir.appending(path: name + ".mp4")
            do {
                try await VideoExport.write(frames: frames, audio: audioURL, to: target)
                guard !Task.isCancelled else { return }
                video = .ready(target)
            } catch {
                if !Task.isCancelled { video = .failed(ClipExportError.failed.message(video: true)) }
            }
        }
    }
}

struct ShareMediaSection: View {
    let model: ReaderModel
    @Bindable var media: ShareMediaModel
    let ayahs: [AyahMarker]
    let video: Bool
    let palette: ReadingPalette
    @State private var player: AVPlayer?
    @State private var playing = false
    @State private var toast: String?
    @State private var pickingReciter = false
    @Environment(\.appColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("القارئ").font(AppFont.ui(13, .semibold)).foregroundStyle(colors.onSurfaceVariant)
                    Text(media.rec.reciter?.name ?? "…").font(AppFont.ui(15, .semibold))
                }
                Spacer()
                Button("تغيير") { pickingReciter = true }
            }
            if let t = media.timing, ayahs.first?.ayahNumber == 1, ClipRange.hasOpening(t) {
                Toggle(isOn: $media.withOpening) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text([1, 9].contains(ayahs[0].surahNumber) ? "مع الاستعاذة" : "مع الاستعاذة والبسملة").font(AppFont.ui(15, .semibold))
                        Text("ما يقرؤه القارئ قبل الآية الأولى.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    }
                }
                .tint(colors.primary)
            }
            if video && ayahs.count > 1 {
                Toggle(isOn: $media.highlight) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("تظليل الآية الجارية").font(AppFont.ui(15, .semibold))
                        Text("تتظلّل كل آية في الفيديو وهي تُتلى.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    }
                }
                .tint(colors.primary)
            }
            statusCard
        }
        .overlay(alignment: .bottom) { if let toast { ToastView(text: toast) } }
        .task(id: "\(media.rec.reciter?.id ?? 0)|\(media.withOpening)|\(ayahs.map(\.verseKey))") { media.prepareAudio(ayahs) }
        .onDisappear { player?.pause() }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            guard let item = note.object as? AVPlayerItem, item === player?.currentItem else { return }
            player?.seek(to: .zero)
            playing = false
        }
        .onChange(of: media.audio) { _, _ in
            player?.pause()
            player = nil
            playing = false
        }
        // The share sheet is already presented from the reader, so the picker hangs off this view.
        .sheet(isPresented: $pickingReciter) { ReciterPicker(rec: media.rec).sheetChrome(palette: palette) }
    }

    @ViewBuilder
    private var statusCard: some View {
        let state = video ? media.video : media.audio
        VStack(alignment: .leading, spacing: 10) {
            switch media.audio {
            case .working(let text): HStack { ProgressView(); Text(text).font(AppFont.bodySmall) }
            case .failed(let msg):
                Text(msg).font(AppFont.bodySmall).foregroundStyle(colors.error)
                Button("إعادة المحاولة") { media.prepareAudio(ayahs, force: true) }
            case .ready(let url) where !video:
                HStack(spacing: 12) {
                    Button {
                        if playing { player?.pause() } else {
                            if (player?.currentItem?.asset as? AVURLAsset)?.url != url { player = AVPlayer(url: url) }
                            model.recitation.pause()
                            player?.play()
                        }
                        playing.toggle()
                    } label: {
                        Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 34)).foregroundStyle(colors.primary)
                    }
                    .accessibilityLabel(playing ? "إيقاف مؤقت" : "استماع إلى المقطع")
                    Text(url.deletingPathExtension().lastPathComponent).font(AppFont.bodySmall).lineLimit(2)
                }
                HStack {
                    ShareLink(item: url, message: Text(media.caption(ayahs))) {
                        Label("مشاركة • \(sizeLabel(url))", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .ready:
                videoState(state)
            case .idle: EmptyView()
            }
        }
        .tint(colors.primary)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceVariant.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func videoState(_ state: ShareMediaModel.State) -> some View {
        switch state {
        case .idle:
            Button {
                media.prepareVideo(ayahs, palette: palette) { model.data?.markers(onPage: $0) ?? [] }
            } label: {
                Label("تجهيز الفيديو", systemImage: "film").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
        case .working(let text): HStack { ProgressView(); Text(text).font(AppFont.bodySmall) }
        case .failed(let msg):
            Text(msg).font(AppFont.bodySmall).foregroundStyle(colors.error)
            Button("إعادة المحاولة") { media.video = .idle }
        case .ready(let url):
            HStack(spacing: 10) {
                ShareLink(item: url, message: Text(media.caption(ayahs))) {
                    Label("مشاركة • \(sizeLabel(url))", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                Button { saveVideo(url) } label: { Image(systemName: "square.and.arrow.down").frame(width: 44, height: 44) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("حفظ")
            }
        }
    }

    private func sizeLabel(_ url: URL) -> String {
        let bytes = Double((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) / 1_048_576
        let text = bytes < 10 ? String(format: "%.1f", bytes) : "\(Int(bytes.rounded()))"
        return Arabic.digits(text).replacingOccurrences(of: ".", with: "٫") + " م.ب"
    }

    private func saveVideo(_ url: URL) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in flash("تعذّر حفظ الفيديو") }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { ok, _ in
                Task { @MainActor in flash(ok ? "حُفظ الفيديو في معرض الصور" : "تعذّر حفظ الفيديو") }
            }
        }
    }

    private func flash(_ text: String) {
        toast = text
        Task { try? await Task.sleep(for: .seconds(2)); toast = nil }
    }
}
