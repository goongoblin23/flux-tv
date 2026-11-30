import AVFoundation
import AVKit
import IPTVCore
import Observation
import SwiftData
import SwiftUI
import UIKit

struct PlayerScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage(AppStorageKey.activeProfile) private var activeProfileID = ""
    @AppStorage(AppStorageKey.userAgent) private var userAgent = LumenUserAgent.fallback

    let channels: [LiveChannel]
    @State private var item: PlayableItem
    @State private var model = PlayerModel()
    @State private var acknowledged = false
    @State private var scrub = 0.0

    init(item: PlayableItem, channels: [LiveChannel]) {
        self.channels = channels
        _item = State(initialValue: item)
    }

    private var needsWarning: Bool {
        PlaybackStrategy.engine(for: item.streamURL) == .vlcFallback && !acknowledged
    }

    private var channelIndex: Int? {
        channels.firstIndex { $0.id == item.mediaID }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if needsWarning {
                warning
            } else {
                PlayerLayerHost(player: model.player, model: model)
                    .ignoresSafeArea()
                if !model.isReady && model.failure == nil {
                    ProgressView()
                        .tint(.white)
                }
                if showChrome {
                    chrome
                }
                if let failure = model.failure {
                    failureCard(failure)
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task(id: item.id) {
            guard !needsWarning else { return }
            start()
        }
        .onDisappear {
            save(position: model.currentSeconds, duration: model.durationSeconds)
            model.teardown()
        }
    }

    private var showChrome: Bool { model.failure == nil }

    private var warning: some View {
        VStack(spacing: 18) {
            Image(systemName: "play.slash")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.warning)
            Text(item.title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(VLCFallback.summary)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Text("See Docs/VLCKit.md in the project for the MobileVLCKit plan.")
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)
            Button("Try with AVPlayer") {
                acknowledged = true
                start()
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            Button("Close", role: .cancel) { dismiss() }
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(28)
    }

    private var chrome: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.bold))
                        .frame(width: 36, height: 36)
                        .background(.black.opacity(0.45), in: Circle())
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.headline)
                        .lineLimit(1)
                    if let subtitle = item.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if item.isLive {
                    Text("LIVE")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.live, in: Capsule())
                }
                AirPlayRouteButton()
                    .frame(width: 36, height: 36)
                if model.pictureInPictureSupported {
                    Button { model.togglePiP() } label: {
                        Image(systemName: "pip.enter")
                            .font(.body.weight(.semibold))
                            .frame(width: 36, height: 36)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            Spacer()
            VStack(spacing: 12) {
                if !item.isLive {
                    VStack(spacing: 6) {
                        Slider(
                            value: Binding(
                                get: { model.isScrubbing ? scrub : model.currentSeconds },
                                set: { scrub = $0 }
                            ),
                            in: 0...max(model.durationSeconds, 1),
                            onEditingChanged: { editing in
                                model.isScrubbing = editing
                                if !editing { model.seek(to: scrub) }
                            }
                        )
                        .tint(Theme.accent)
                        HStack {
                            Text(Self.clock(model.isScrubbing ? scrub : model.currentSeconds))
                            Spacer()
                            Text(Self.clock(model.durationSeconds))
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                    }
                }
                HStack(spacing: 28) {
                    if item.isLive {
                        zapButton(systemName: "backward.end.fill", enabled: channelIndex != nil) { zap(-1) }
                    } else if item.resumeSeconds > 0 || model.currentSeconds > 15 {
                        Button("Start over") { model.restart() }
                            .font(.subheadline.weight(.semibold))
                    }
                    Button { model.togglePlay() } label: {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28, weight: .bold))
                            .frame(width: 64, height: 64)
                            .background(.white, in: Circle())
                            .foregroundStyle(.black)
                    }
                    if item.isLive {
                        zapButton(systemName: "forward.end.fill", enabled: channelIndex != nil) { zap(1) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .padding(.top, 20)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .top, endPoint: .bottom)
            )
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
    }

    private func failureCard(_ message: String) -> some View {
        VStack(spacing: 12) {
            Text("Playback failed")
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Button("Try again") { start() }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
        }
        .padding(24)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(24)
    }

    private func zapButton(systemName: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    private func zap(_ delta: Int) {
        guard let index = channelIndex, !channels.isEmpty else { return }
        let next = (index + delta + channels.count) % channels.count
        let channel = channels[next]
        save(position: 0, duration: 0)
        item = LibraryActions.playable(channel: channel, guide: EPGIndex(programmes: []))
        acknowledged = PlaybackStrategy.engine(for: item.streamURL) != .vlcFallback
    }

    private func start() {
        let context = context
        let profileID = LibraryActions.profile(in: profiles, activeID: activeProfileID)?.uuid
        let current = item
        let agent = userAgent.isEmpty ? LumenUserAgent.fallback : userAgent
        model.onTick = { position, duration in
            guard let profileID else { return }
            LibraryActions.recordProgress(
                context: context,
                profileID: profileID,
                item: current,
                position: position,
                duration: duration
            )
        }
        model.load(item: current, userAgent: agent)
    }

    private func save(position: Double, duration: Double) {
        guard let profile = LibraryActions.profile(in: profiles, activeID: activeProfileID) else { return }
        LibraryActions.recordProgress(
            context: context,
            profileID: profile.uuid,
            item: item,
            position: position,
            duration: duration
        )
    }

    private static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}

@MainActor
@Observable
final class PlayerModel {
    let player = AVPlayer()
    var isPlaying = false
    var currentSeconds = 0.0
    var durationSeconds = 0.0
    var isReady = false
    var failure: String?
    var isScrubbing = false
    var pictureInPictureSupported = false
    var togglePiP: () -> Void = {}
    var onTick: ((Double, Double) -> Void)?
    private var lastProgressSave = Date.distantPast

    private var token: Any?
    private var statusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var failedObserver: NSObjectProtocol?
    private var didSeekResume = false

    func load(item: PlayableItem, userAgent: String) {
        teardownObservers()
        failure = nil
        isReady = false
        didSeekResume = false
        currentSeconds = 0
        durationSeconds = 0
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
        let asset = AVURLAsset(
            url: item.streamURL,
            options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": userAgent]]
        )
        let playerItem = AVPlayerItem(asset: asset)
        statusObservation = playerItem.observe(\.status, options: [.initial, .new]) { [weak self] playerItem, _ in
            let status = playerItem.status
            let error = playerItem.error
            Task { @MainActor in
                self?.handle(status: status, error: error, item: item)
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.isPlaying = false }
        }
        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] notification in
            let message = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            Task { @MainActor in
                self?.failure = message ?? "Playback stopped before the end."
                self?.isPlaying = false
            }
        }
        player.replaceCurrentItem(with: playerItem)
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        player.play()
        isPlaying = true
        let interval = CMTime(seconds: 1, preferredTimescale: 600)
        token = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                self?.handleTick(time)
            }
        }
    }

    func togglePlay() {
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    func seek(to seconds: Double) {
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        currentSeconds = max(0, seconds)
    }

    func restart() {
        seek(to: 0)
        player.play()
        isPlaying = true
    }

    func teardown() {
        onTick = nil
        player.pause()
        teardownObservers()
        player.replaceCurrentItem(with: nil)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func handle(status: AVPlayerItem.Status, error: Error?, item: PlayableItem) {
        switch status {
        case .readyToPlay:
            isReady = true
            let duration = player.currentItem?.duration.seconds ?? 0
            if duration.isFinite { durationSeconds = duration }
            if !didSeekResume, !item.isLive, item.resumeSeconds >= 15 {
                didSeekResume = true
                seek(to: item.resumeSeconds)
            }
            failure = nil
        case .failed:
            failure = error?.localizedDescription ?? "This stream could not be played."
            isPlaying = false
        default:
            break
        }
    }

    private func handleTick(_ time: CMTime) {
        guard !isScrubbing else { return }
        if time.seconds.isFinite { currentSeconds = time.seconds }
        let duration = player.currentItem?.duration.seconds ?? 0
        if duration.isFinite, duration > 0 { durationSeconds = duration }
        guard Date().timeIntervalSince(lastProgressSave) >= 5 else { return }
        lastProgressSave = Date()
        onTick?(currentSeconds, durationSeconds)
    }

    private func teardownObservers() {
        if let token {
            player.removeTimeObserver(token)
            self.token = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let failedObserver { NotificationCenter.default.removeObserver(failedObserver) }
        endObserver = nil
        failedObserver = nil
    }
}

struct PlayerLayerHost: UIViewControllerRepresentable {
    var player: AVPlayer
    var model: PlayerModel

    func makeUIViewController(context: Context) -> PlayerHostController {
        let controller = PlayerHostController()
        controller.attach(player: player, model: model)
        return controller
    }

    func updateUIViewController(_ controller: PlayerHostController, context: Context) {
        controller.attach(player: player, model: model)
    }
}

final class PlayerHostController: UIViewController, AVPictureInPictureControllerDelegate {
    private let layerView = PlayerLayerView()
    private var pip: AVPictureInPictureController?
    private var backgroundObserver: NSObjectProtocol?
    private weak var model: PlayerModel?

    func attach(player: AVPlayer, model: PlayerModel) {
        self.model = model
        layerView.playerLayer.player = player
        model.togglePiP = { [weak self] in
            self?.togglePiP()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        layerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(layerView)
        NSLayoutConstraint.activate([
            layerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            layerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            layerView.topAnchor.constraint(equalTo: view.topAnchor),
            layerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        layerView.playerLayer.videoGravity = .resizeAspect
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.startPiPIfPossible()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        configurePiP()
    }

    private func configurePiP() {
        guard pip == nil, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let source = AVPictureInPictureController.ContentSource(playerLayer: layerView.playerLayer)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.delegate = self
        pip = controller
        model?.pictureInPictureSupported = true
    }

    private func togglePiP() {
        guard let pip else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else if pip.isPictureInPicturePossible {
            pip.startPictureInPicture()
        }
    }

    private func startPiPIfPossible() {
        guard let pip, !pip.isPictureInPictureActive, pip.isPictureInPicturePossible else { return }
        pip.startPictureInPicture()
    }

    deinit {
        if let backgroundObserver {
            NotificationCenter.default.removeObserver(backgroundObserver)
        }
    }
}

final class PlayerLayerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct AirPlayRouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = true
        view.tintColor = .white
        view.activeTintColor = UIColor(red: 0.49, green: 0.36, blue: 1, alpha: 1)
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
