// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  TrailerPreviewViewController.swift
//  Rivulet
//
//  Hold Select on a Home tile: one centred popup with the title's trailer (autoplaying, looping,
//  with sound) and four actions under it: Play, Watchlist, More and Close. More opens the tile menu
//  (the old long-press actions) over the popup, with the trailer still playing.
//
//  Built like TileMenuPopupViewController, which is known to work on tvOS 26: its buttons are plain
//  focusable views that own Select through a press-typed tap, not UIButtons. Only one of these can
//  be up at a time (`isShowing`), and Home refuses to open anything else while it is.
//
//  The trailer is the Plex "extra" attached to the movie or show (an episode or season uses its
//  show's), played through the server's HLS endpoint.
//

import AVFoundation
import UIKit

// MARK: - Finding the trailer

@MainActor
enum TrailerResolver {

    /// The title that carries the trailer: a show for its episodes and seasons.
    static func owner(of item: MediaItem) -> MediaItemRef {
        switch item.kind {
        case .episode: return item.grandparentRef ?? item.parentRef ?? item.ref
        case .season: return item.parentRef ?? item.ref
        default: return item.ref
        }
    }

    /// The trailer extra per title, or nothing when the title has none. A failed lookup is not
    /// kept, so the next hold asks again. The HLS URL is built per open, never kept: it names a
    /// transcode session.
    private static var extras: [MediaItemRef: MediaItemDetail.Extra] = [:]
    private static var withoutTrailer: Set<MediaItemRef> = []

    /// A URL AVPlayer can open, or nil when the title has no trailer this panel can play
    /// (Jellyfin and Emby trailers are YouTube links, which only open in the YouTube app).
    static func trailerURL(for item: MediaItem) async -> URL? {
        let ref = owner(of: item)
        if withoutTrailer.contains(ref) { return nil }
        guard let provider = MediaProviderRegistry.shared.provider(for: ref.providerID),
              provider.kind == .plex else { return nil }
        let extra: MediaItemDetail.Extra
        if let known = extras[ref] {
            extra = known
        } else {
            guard let detail = try? await provider.fullDetail(for: ref) else { return nil }
            guard let found = detail.extras.first(where: \.isTrailer) else {
                withoutTrailer.insert(ref)
                return nil
            }
            extras[ref] = found
            extra = found
        }
        return plexURL(for: extra)
    }

    private static func plexURL(for extra: MediaItemDetail.Extra) -> URL? {
        guard let server = MediaProviderRegistry.shared.plexServer(for: extra.providerID) else { return nil }
        let key = extra.playbackKey ?? extra.id
        switch ExtraPlaybackKey.route(for: key) {
        case .libraryMetadata(let ratingKey):
            return PlexNetworkManager.shared.buildDirectStreamURL(
                serverURL: server.address, authToken: server.token, ratingKey: ratingKey)
        case .directPartPath(let path):
            // A Plex-hosted extra has no library item to transcode: open its file as is.
            guard var components = URLComponents(string: server.address + path) else { return nil }
            components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "X-Plex-Token", value: server.token)]
            return components.url
        }
    }
}

// MARK: - The video surface

private final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    var player: AVPlayer? {
        get { playerLayer.player }
        set { playerLayer.player = newValue }
    }
}

// MARK: - Action button

/// A focusable capsule: icon and title, white when focused. Select arrives through a press-typed
/// tap, as in the tile menu's rows. The tap needs its press to begin on the button, so the release
/// of the hold that opened the popup can never press anything.
@MainActor
private final class PanelButton: UIView {

    var onSelect: (() -> Void)?
    /// Ignores Select and dims, for a button that is waiting on the server.
    var isBusy = false { didSet { alpha = isBusy ? 0.5 : 1 } }

    private let highlight = UIView()
    private let iconView = UIImageView()
    private let label = UILabel()
    private let prominent: Bool

    override var canBecomeFocused: Bool { !isHidden }

    init(title: String, image: String, prominent: Bool = false) {
        self.prominent = prominent
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        highlight.layer.cornerRadius = 36
        highlight.layer.cornerCurve = .continuous
        highlight.isUserInteractionEnabled = false
        highlight.translatesAutoresizingMaskIntoConstraints = false
        addSubview(highlight)

        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
        iconView.setContentHuggingPriority(.required, for: .horizontal)

        label.font = .systemFont(ofSize: 27, weight: .semibold)
        label.numberOfLines = 1

        let row = UIStackView(arrangedSubviews: [iconView, label])
        row.axis = .horizontal
        row.spacing = 12
        row.alignment = .center
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 72),
            highlight.leadingAnchor.constraint(equalTo: leadingAnchor),
            highlight.trailingAnchor.constraint(equalTo: trailingAnchor),
            highlight.topAnchor.constraint(equalTo: topAnchor),
            highlight.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 30),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -30),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        set(title: title, image: image)
        applyAppearance(focused: false)

        let tap = UITapGestureRecognizer(target: self, action: #selector(selected))
        tap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func set(title: String, image: String) {
        label.text = title
        iconView.image = UIImage(systemName: image)
        // An icon-only button (empty title) drops the gap.
        label.isHidden = title.isEmpty
    }

    @objc private func selected() {
        guard !isBusy else { return }
        onSelect?()
    }

    private func applyAppearance(focused: Bool) {
        if focused {
            highlight.backgroundColor = .white
            label.textColor = .black
            iconView.tintColor = .black
            transform = CGAffineTransform(scaleX: 1.07, y: 1.07)
        } else {
            highlight.backgroundColor = UIColor.white.withAlphaComponent(prominent ? 0.30 : 0.16)
            label.textColor = .white
            iconView.tintColor = .white
            transform = .identity
        }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext,
                                 with coordinator: UIFocusAnimationCoordinator) {
        let focused = context.nextFocusedView === self
        coordinator.addCoordinatedAnimations({ self.applyAppearance(focused: focused) })
    }
}

// MARK: - The popup

@MainActor
final class TrailerPreviewViewController: UIViewController {

    /// Settings > Appearance > Home > Trailer Panel. On by default; off gives the old tile menu back.
    static let settingKey = "homeTrailerPanel"

    /// True from the moment a popup is made until it has gone. Home checks it before opening
    /// anything, so two popups can never stack.
    private(set) static var isShowing = false

    /// Whether holding Select on this tile opens the popup (video titles only).
    static func isAvailable(for item: MediaItem) -> Bool {
        guard SettingsStore.bool(settingKey, default: true), item.isMusic != true else { return false }
        switch item.kind {
        case .movie, .show, .season, .episode: return !item.isMetadataOnly
        default: return false
        }
    }

    private enum WatchlistState { case checking, off, on, busy, failed, unavailable }

    private let item: MediaItem
    private let onPlay: () -> Void
    /// Builds the rows of the tile menu that More opens.
    private let menuSections: @MainActor () async -> [[TileMenuAction]]

    private let card = UIVisualEffectView(effect: nil)
    private let videoView = PlayerLayerView()
    private let statusLabel = UILabel()
    private let playButton: PanelButton
    private let watchlistButton = PanelButton(title: "", image: "bookmark")
    private let moreButton = PanelButton(title: String(localized: "More"), image: "ellipsis")
    private let closeButton = PanelButton(title: String(localized: "Close"), image: "xmark")

    private var player: AVPlayer?
    private var statusObservation: NSKeyValueObservation?
    private var loopObserver: NSObjectProtocol?
    private var resolveTask: Task<Void, Never>?
    private var watchlistTask: Task<Void, Never>?
    private var menuTask: Task<Void, Never>?
    private var loadedSections: [[TileMenuAction]]?
    private var watchlist: WatchlistState = .checking
    private var watchlistTarget = true
    private var isOpeningMore = false
    private var isClosing = false
    /// Buttons ignore Select until this time, a beat after the popup has appeared.
    private var acceptsInputAfter: CFTimeInterval = .infinity

    init(item: MediaItem, onPlay: @escaping () -> Void,
         menuSections: @escaping @MainActor () async -> [[TileMenuAction]]) {
        self.item = item
        self.onPlay = onPlay
        self.menuSections = menuSections
        self.playButton = PanelButton(
            title: item.isInProgress ? String(localized: "Resume") : String(localized: "Play"),
            image: "play.fill", prominent: true)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        Self.isShowing = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.6)

        // Liquid Glass on tvOS 26; a blur before that.
        if #available(tvOS 26.0, *) {
            card.effect = UIGlassEffect()
        } else {
            card.effect = UIBlurEffect(style: .dark)
        }
        card.layer.cornerRadius = 40
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        videoView.backgroundColor = .black
        videoView.playerLayer.videoGravity = .resizeAspect
        videoView.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.text = String(localized: "Loading trailer…")
        statusLabel.textColor = .gray
        statusLabel.font = .preferredFont(forTextStyle: .body)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        videoView.addSubview(statusLabel)

        let titleLabel = UILabel()
        titleLabel.text = item.title
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 38, weight: .semibold)
        titleLabel.numberOfLines = 2

        let subtitleLabel = UILabel()
        subtitleLabel.text = subtitle()
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.65)
        subtitleLabel.font = .preferredFont(forTextStyle: .callout)
        subtitleLabel.isHidden = subtitleLabel.text?.isEmpty ?? true

        playButton.onSelect = { [weak self] in self?.guarded { self?.close { self?.onPlay() } } }
        watchlistButton.onSelect = { [weak self] in self?.guarded { self?.toggleWatchlist() } }
        moreButton.onSelect = { [weak self] in self?.guarded { self?.openMore() } }
        closeButton.onSelect = { [weak self] in self?.guarded { self?.close(then: nil) } }
        watchlistButton.isHidden = true

        let buttons = UIStackView(arrangedSubviews: [playButton, watchlistButton, moreButton, closeButton])
        buttons.axis = .horizontal
        buttons.spacing = 20
        buttons.alignment = .center

        let text = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel, buttons])
        text.axis = .vertical
        text.spacing = 8
        text.setCustomSpacing(26, after: subtitleLabel)
        text.setCustomSpacing(26, after: titleLabel)
        text.alignment = .leading
        text.isLayoutMarginsRelativeArrangement = true
        text.layoutMargins = UIEdgeInsets(top: 28, left: 40, bottom: 40, right: 40)

        let column = UIStackView(arrangedSubviews: [videoView, text])
        column.axis = .vertical
        column.alignment = .fill
        column.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(column)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.6),
            column.topAnchor.constraint(equalTo: card.contentView.topAnchor),
            column.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor),
            column.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor),
            videoView.heightAnchor.constraint(equalTo: videoView.widthAnchor, multiplier: 9.0 / 16.0),
            statusLabel.centerXAnchor.constraint(equalTo: videoView.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: videoView.centerYAnchor),
        ])

        // Menu closes the popup (the buttons own Select; nothing else does).
        let menuTap = UITapGestureRecognizer(target: self, action: #selector(menuPressed))
        menuTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        view.addGestureRecognizer(menuTap)

        resolveTask = Task { [weak self] in await self?.loadTrailer() }
        watchlistTask = Task { [weak self] in await self?.checkWatchlist() }
        // Built while the trailer loads, so More answers at once.
        menuTask = Task { [weak self] in
            guard let self else { return }
            let sections = await self.menuSections()
            guard !Task.isCancelled else { return }
            self.loadedSections = sections
        }
    }

    private func subtitle() -> String {
        var parts: [String] = []
        if let series = item.seriesTitle { parts.append(series) }
        if let year = item.year { parts.append(String(year)) }
        if let rating = item.contentRating { parts.append(rating) }
        return parts.joined(separator: " · ")
    }

    @objc private func menuPressed() { close(then: nil) }

    /// Runs a button's action once the popup has been up a moment.
    private func guarded(_ action: () -> Void) {
        guard !isClosing, CACurrentMediaTime() >= acceptsInputAfter else { return }
        action()
    }

    // MARK: Focus

    /// Where focus goes when asked: Play at first, More again once its menu has closed.
    private var focusTarget: UIView?

    override var preferredFocusEnvironments: [UIFocusEnvironment] { [focusTarget ?? playButton] }

    /// Focus stays on the popup: the tile that was held is still alive underneath. The menu More
    /// opens sits over the popup, and focus has to be free to move into it.
    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        guard presentedViewController == nil, let next = context.nextFocusedView else { return true }
        return next.isDescendant(of: view)
    }

    private func claimFocus() {
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    // MARK: Lifecycle

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Barely visible, not clear: the focus engine skips views at alpha 0.
        view.alpha = 0.01
        card.alpha = 0.01
        card.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        acceptsInputAfter = CACurrentMediaTime() + 0.4
        UIView.animate(withDuration: 0.3, delay: 0, options: [.allowUserInteraction], animations: {
            self.view.alpha = 1
            self.card.alpha = 1
            self.card.transform = .identity
        }, completion: { [weak self] _ in
            guard let self, !self.isClosing else { return }
            self.claimFocus()
        })
        claimFocus()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopPlayback()
        Self.isShowing = false
    }

    /// Fades out, then runs `next` once the popup is gone.
    private func close(then next: (() -> Void)?) {
        guard !isClosing else { return }
        isClosing = true
        stopPlayback()
        UIView.animate(withDuration: 0.2, animations: {
            self.view.alpha = 0
            self.card.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        }, completion: { _ in
            self.dismiss(animated: false) { next?() }
        })
    }

    // MARK: More

    /// Opens the tile menu over the popup. The trailer keeps playing behind it. Choosing a row
    /// closes the popup and then runs the row, so what it opens never lands on a live trailer;
    /// cancelling the menu hands focus back to More.
    private func openMore() {
        guard !isOpeningMore else { return }
        isOpeningMore = true
        Task { [weak self] in
            guard let self else { return }
            if self.loadedSections == nil { await self.menuTask?.value }
            self.isOpeningMore = false
            let sections = (self.loadedSections ?? []).filter { !$0.isEmpty }
            guard !sections.isEmpty, !self.isClosing, self.presentedViewController == nil else { return }
            let menu = TileMenuPopupViewController(
                sections: sections, sourceFrame: self.moreButton.convert(self.moreButton.bounds, to: nil))
            menu.runsActionThrough = { [weak self] run in
                guard let self else { run(); return }
                self.close { run() }
            }
            menu.onDismiss = { [weak self] in self?.menuClosed() }
            self.present(menu, animated: false)
        }
    }

    private func menuClosed() {
        // A row was chosen: the popup is already closing and carries the action out.
        guard !isClosing else { return }
        focusTarget = moreButton
        claimFocus()
    }

    // MARK: Playback

    private func loadTrailer() async {
        guard let url = await TrailerResolver.trailerURL(for: item), !Task.isCancelled else {
            if !Task.isCancelled { statusLabel.text = String(localized: "No trailer available") }
            return
        }
        startPlayback(url)
    }

    private func startPlayback(_ url: URL) {
        let playerItem = AVPlayerItem(url: url)
        // A preview, not the film: 1080p is plenty and starts faster.
        playerItem.preferredMaximumResolution = CGSize(width: 1920, height: 1080)
        let player = AVPlayer(playerItem: playerItem)
        player.actionAtItemEnd = .none
        self.player = player
        videoView.player = player

        statusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] observed, _ in
            let status = observed.status
            Task { @MainActor in self?.playerStatusChanged(status) }
        }
        loopObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: playerItem, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.player?.seek(to: .zero)
                self?.player?.play()
            }
        }
        player.play()
    }

    private func playerStatusChanged(_ status: AVPlayerItem.Status) {
        switch status {
        case .readyToPlay: statusLabel.isHidden = true
        case .failed:
            statusLabel.isHidden = false
            statusLabel.text = String(localized: "Couldn't play this trailer")
        default: break
        }
    }

    private func stopPlayback() {
        resolveTask?.cancel()
        watchlistTask?.cancel()
        menuTask?.cancel()
        statusObservation = nil
        if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        loopObserver = nil
        player?.pause()
        videoView.player = nil
        player = nil
    }

    // MARK: Watchlist

    private var provider: (any MediaProvider)? {
        MediaProviderRegistry.shared.provider(for: item.ref.providerID)
    }

    private func checkWatchlist() async {
        guard let provider, provider.supportsWatchlist, Self.isWatchlistable(item.kind) else {
            apply(.unavailable)
            return
        }
        let on = await provider.isOnWatchlist(item.ref)
        guard !Task.isCancelled else { return }
        apply(on ? .on : .off)
    }

    private static func isWatchlistable(_ kind: MediaKind) -> Bool {
        switch kind {
        case .movie, .show, .season, .episode: return true
        default: return false
        }
    }

    /// Adds the title to the watchlist, or takes it off. A retry after a failure repeats the
    /// attempt that failed. Episodes and seasons go on as their show; the provider does that.
    private func toggleWatchlist() {
        guard let provider else { return }
        let add: Bool
        switch watchlist {
        case .off: add = true
        case .on: add = false
        case .failed: add = watchlistTarget
        default: return
        }
        watchlistTarget = add
        apply(.busy)
        watchlistTask?.cancel()
        let ref = item.ref
        watchlistTask = Task { [weak self] in
            do {
                if add { try await provider.addToWatchlist(ref) } else { try await provider.removeFromWatchlist(ref) }
                self?.apply(add ? .on : .off)
            } catch {
                self?.apply(.failed)
            }
        }
    }

    private func apply(_ state: WatchlistState) {
        watchlist = state
        switch state {
        case .checking: watchlistButton.set(title: String(localized: "Watchlist…"), image: "bookmark")
        case .off: watchlistButton.set(title: String(localized: "Add to Watchlist"), image: "bookmark")
        case .on: watchlistButton.set(title: String(localized: "Remove from Watchlist"), image: "bookmark.fill")
        case .busy: watchlistButton.set(title: String(localized: "Updating…"), image: "bookmark")
        case .failed: watchlistButton.set(title: String(localized: "Couldn't update, retry"), image: "bookmark")
        case .unavailable: break
        }
        watchlistButton.isBusy = state == .checking || state == .busy
        // Hidden when there is nothing to add to (Jellyfin and Emby have no Plex watchlist).
        watchlistButton.isHidden = state == .unavailable
    }
}
