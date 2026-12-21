import MidgarCore
import PsybeamCore
import UIKit

extension ConversationViewController {
    func layoutVisualizer() {
        visualizer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(visualizer)
        NSLayoutConstraint.activate([
            visualizer.topAnchor.constraint(equalTo: view.topAnchor),
            visualizer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            visualizer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            visualizer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    func layoutConvo() {
        convoRoot.translatesAutoresizingMaskIntoConstraints = false
        convoRoot.alpha = 0
        view.addSubview(convoRoot)
        pin(convoRoot)
        convoRoot.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleScreenTap)))

        configureLabels()
        configureGearButton()
        configureLanguageBar()
        configureTalkButtons()
        configureCloudBadge()
        configureConsentButton()
        configureMicSettingsButton()
        configureNoticeButton()

        buttonRow.addArrangedSubview(meButton)
        buttonRow.addArrangedSubview(themButton)
        buttonRow.axis = .horizontal
        buttonRow.distribution = .fillEqually
        buttonRow.spacing = 14
        buttonRow.translatesAutoresizingMaskIntoConstraints = false

        captionCard.translatesAutoresizingMaskIntoConstraints = false
        convoRoot.addSubview(captionCard)
        transcriptRail.translatesAutoresizingMaskIntoConstraints = false
        convoRoot.addSubview(transcriptRail)
        [statusLabel, promptLabel, translatedLabel, sourceLabel, consentButton, micSettingsButton, noticeButton, coachLabel, buttonRow, gearGlass, languageBarHost, cloudBadge]
            .forEach { convoRoot.addSubview($0) }
        convoRoot.insertSubview(cloudBadgePill, belowSubview: cloudBadge)
        installCloudBadgePill()
        configureModeSwitch()
        convoRoot.addLayoutGuide(captionColumn)
        convoRoot.addLayoutGuide(controlColumn)

        NSLayoutConstraint.activate(
            columnConstraints() + captionConstraints() + controlConstraints() + topBarConstraints()
                + stackedConstraints + railConstraints())
    }

    /// The two zones' horizontal extents. Their constants are the only thing a
    /// layout plan changes, so every label and button hangs off these guides.
    /// They hang off the left edge, not the leading one: the plan's numbers are
    /// physical, because the bar and the fold do not mirror in a right-to-left
    /// language.
    func columnConstraints() -> [NSLayoutConstraint] {
        [
            captionColumnConstraints.0, captionColumnConstraints.1,
            controlColumnConstraints.0, controlColumnConstraints.1,
        ]
    }

    func captionConstraints() -> [NSLayoutConstraint] {
        [
            translatedLabel.leadingAnchor.constraint(equalTo: captionColumn.leadingAnchor),
            translatedLabel.trailingAnchor.constraint(equalTo: captionColumn.trailingAnchor),
            captionCenter,
            promptCenter,

            statusLabel.topAnchor.constraint(greaterThanOrEqualTo: gearGlass.bottomAnchor, constant: 34).ranked(Self.belowTopBar),
            statusLabel.centerXAnchor.constraint(equalTo: captionColumn.centerXAnchor),

            sourceLabel.leadingAnchor.constraint(equalTo: captionColumn.leadingAnchor),
            sourceLabel.trailingAnchor.constraint(equalTo: captionColumn.trailingAnchor),

            consentButton.topAnchor.constraint(equalTo: translatedLabel.bottomAnchor, constant: 28),
            consentButton.centerXAnchor.constraint(equalTo: captionColumn.centerXAnchor),
            consentButton.leadingAnchor.constraint(greaterThanOrEqualTo: captionColumn.leadingAnchor),
            consentButton.trailingAnchor.constraint(lessThanOrEqualTo: captionColumn.trailingAnchor),

            micSettingsButton.topAnchor.constraint(equalTo: translatedLabel.bottomAnchor, constant: 28),
            micSettingsButton.centerXAnchor.constraint(equalTo: captionColumn.centerXAnchor),
            micSettingsButton.leadingAnchor.constraint(greaterThanOrEqualTo: captionColumn.leadingAnchor),
            micSettingsButton.trailingAnchor.constraint(lessThanOrEqualTo: captionColumn.trailingAnchor),

            promptLabel.leadingAnchor.constraint(equalTo: captionColumn.leadingAnchor),
            promptLabel.trailingAnchor.constraint(equalTo: captionColumn.trailingAnchor),

            coachLabel.leadingAnchor.constraint(equalTo: captionColumn.leadingAnchor),
            coachLabel.trailingAnchor.constraint(equalTo: captionColumn.trailingAnchor),
            coachLabel.topAnchor.constraint(greaterThanOrEqualTo: sourceLabel.bottomAnchor, constant: 12),
        ] + translationHeroConstraints
    }

    /// The status above and the heard line below whichever label holds the stage.
    func heroConstraints(around hero: UILabel) -> [NSLayoutConstraint] {
        [
            statusLabel.bottomAnchor.constraint(equalTo: hero.topAnchor, constant: -Self.statusGap),
            sourceLabel.topAnchor.constraint(equalTo: hero.bottomAnchor, constant: Self.sourceGap),
        ]
    }

    func controlConstraints() -> [NSLayoutConstraint] {
        [
            buttonRow.leadingAnchor.constraint(equalTo: controlColumn.leadingAnchor),
            buttonRow.trailingAnchor.constraint(equalTo: controlColumn.trailingAnchor),
            buttonRowHeight,
            cloudBadge.centerXAnchor.constraint(equalTo: controlColumn.centerXAnchor),
        ]
    }

    func topBarConstraints() -> [NSLayoutConstraint] {
        let safe = convoRoot.safeAreaLayoutGuide
        return [
            noticeButton.topAnchor.constraint(equalTo: gearGlass.bottomAnchor, constant: 12),
            noticeButton.centerXAnchor.constraint(equalTo: captionColumn.centerXAnchor),
            noticeButton.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 20),
            noticeButton.trailingAnchor.constraint(lessThanOrEqualTo: safe.trailingAnchor, constant: -20),

            gearGlass.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            gearGlass.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20),
            gearGlass.widthAnchor.constraint(equalToConstant: 46),
            gearGlass.heightAnchor.constraint(equalToConstant: 46),

            languageBarHost.centerYAnchor.constraint(equalTo: gearGlass.centerYAnchor),
            languageBarCenterX,
            languageBarHost.leadingAnchor.constraint(greaterThanOrEqualTo: gearGlass.trailingAnchor, constant: 8),
            languageBarHost.trailingAnchor.constraint(lessThanOrEqualTo: safe.trailingAnchor, constant: -20),
            languageBarHost.heightAnchor.constraint(equalToConstant: 42),
        ]
    }

    /// The talk buttons along the bottom with the cloud badge above them, and
    /// the coach line above the badge: the phone layout.
    var stackedConstraints: [NSLayoutConstraint] {
        [stackedRowBottom, stackedBadgeBottom, stackedCoachBottom]
    }

    /// The talk buttons in a column under the language bar with the badge
    /// beneath them, and the coach line at the foot of the caption zone.
    var sideBySideConstraints: [NSLayoutConstraint] {
        [sideRowBottom, sideBadgeBottom, sideCoachBottom]
    }

    /// The transcript column on the leading edge of a wide canvas, under the
    /// gear and the language bar and clear of the bottom edge, with the shade
    /// behind the caption following the words it has to keep legible.
    func railConstraints() -> [NSLayoutConstraint] {
        let safe = convoRoot.safeAreaLayoutGuide
        return [
            railWidth,
            transcriptRail.leadingAnchor.constraint(equalTo: convoRoot.leadingAnchor, constant: 10),
            transcriptRail.topAnchor.constraint(equalTo: safe.topAnchor, constant: 66),
            transcriptRail.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12),

            captionCard.leadingAnchor.constraint(equalTo: captionColumn.leadingAnchor, constant: -12),
            captionCard.trailingAnchor.constraint(equalTo: captionColumn.trailingAnchor, constant: 12),
            cardTop,
            captionCard.bottomAnchor.constraint(equalTo: sourceLabel.bottomAnchor, constant: 22),
        ]
    }

    /// The caption sits just above centre, but gives way upward rather than let
    /// it and its source line run into the coach line above the buttons. That
    /// happens with a long caption on the smallest screens, including the
    /// 375×667 window an iPad runs this iPhone app in. Centring ranks just
    /// below the labels' compression resistance, so the caption moves instead
    /// of the coach line or the cloud badge being squeezed.
    func makeCaptionCenter(for label: UILabel) -> NSLayoutConstraint {
        label.centerYAnchor.constraint(equalTo: convoRoot.centerYAnchor, constant: -40).ranked(.defaultHigh - 1)
    }

    /// Staying clear of the top bar outranks centring and gives way to the words' own height.
    static let belowTopBar = UILayoutPriority(UILayoutPriority.defaultHigh.rawValue - 0.5)

    /// Centred when it fits, but free to slide right: centred, the room left of
    /// it ends at the gear, which on a 375pt screen is too narrow for two long
    /// language names and made them wrap.
    func makeLanguageBarCenterX() -> NSLayoutConstraint {
        let centering = languageBarHost.centerXAnchor.constraint(equalTo: convoRoot.leftAnchor)
        centering.priority = .defaultHigh - 1
        return centering
    }

    /// Re-plans on every layout pass, because the window changes size when the
    /// display or the fold does. Reserved regions can arrive a pass late, so a
    /// new size queues one more pass to read them.
    func applyLayoutPlan() {
        let size = convoRoot.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if size != plannedSize {
            plannedSize = size
            DispatchQueue.main.async { [weak self] in self?.view.setNeedsLayout() }
        }
        let insets = convoRoot.safeAreaInsets
        let fold = foldRegion()
        let plan = ConversationLayoutPlan(
            size: size, safeInsets: insets, fold: fold?.frame, foldIsActive: fold?.isActive ?? false,
            topBarBottom: insets.top + 8 + 46 + 12)
        guard plan != appliedPlan else { return }
        let previous = appliedPlan
        appliedPlan = plan
        captionColumnConstraints.0.constant = plan.captionColumn.lowerBound
        captionColumnConstraints.1.constant = plan.captionColumn.upperBound
        controlColumnConstraints.0.constant = plan.controlColumn.lowerBound
        controlColumnConstraints.1.constant = plan.controlColumn.upperBound
        languageBarCenterX.constant = plan.languageBarCenterX
        captionCenter.constant = plan.captionCenterOffset
        promptCenter.constant = plan.captionCenterOffset
        buttonRowHeight.constant = plan.buttonRowHeight
        meButton.setScale(plan.controlScale)
        themButton.setScale(plan.controlScale)
        railWidth.constant = plan.transcriptWidth
        transcriptRail.isHidden = plan.transcriptWidth == 0
        if !transcriptRail.isHidden { transcriptRail.show(turns) }
        if previous?.arrangement != plan.arrangement { applyArrangement(plan.arrangement) }
        if previous?.captionPointSize != plan.captionPointSize { captionSizeChanged() }
    }

    func applyArrangement(_ arrangement: ConversationLayoutPlan.Arrangement) {
        switch arrangement {
        case .stacked:
            NSLayoutConstraint.deactivate(sideBySideConstraints)
            NSLayoutConstraint.activate(stackedConstraints)
            buttonRow.axis = .horizontal
        case .sideBySide:
            NSLayoutConstraint.deactivate(stackedConstraints)
            NSLayoutConstraint.activate(sideBySideConstraints)
            buttonRow.axis = .vertical
        }
    }

    func captionSizeChanged() {
        UIView.performWithoutAnimation {
            refreshResting()
            refitCaption()
        }
    }

    /// The fold's frame and whether the device is bent enough for it to be a
    /// real gap. The frame does not change with the pose, so a landscape window
    /// can divide on it either way; a tall one only moves its caption above it
    /// while the fold is actually there, or a flat window would leave the lower
    /// half empty for no reason.
    func foldRegion() -> (frame: CGRect, isActive: Bool)? {
        #if canImport(UIKit, _version: 9127.0.85)
        if #available(iOS 27.1, *) {
            guard let region = convoRoot.reservedRegions(kind: .division, options: .includeInactive).first
            else { return nil }
            return (region.frame, region.isActive)
        }
        #endif
        return nil
    }
}

extension NSLayoutConstraint {
    func ranked(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
