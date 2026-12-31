import AppKit
import SwiftUI

/// Non-intrusive, non-activating floating HUD anchored near the top-right menu bar.
@MainActor
public final class NudgePanelController {
    private var panel: NSPanel?

    public init() {}

    public func show(appState: AppState) {
        if panel == nil {
            let newPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 360, height: 220),
                styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            newPanel.isFloatingPanel = true
            newPanel.level = .floating
            newPanel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
            newPanel.isOpaque = false
            newPanel.backgroundColor = .clear
            newPanel.hasShadow = true
            newPanel.isMovableByWindowBackground = true
            newPanel.hidesOnDeactivate = false
            self.panel = newPanel
        }

        guard let panel else { return }
        let hosting = NSHostingView(rootView: NudgeCardView(appState: appState))
        hosting.frame = NSRect(x: 0, y: 0, width: 360, height: 220)
        panel.contentView = hosting
        panel.setContentSize(NSSize(width: 360, height: 220))

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let x = visible.maxX - 360 - 16
            let y = visible.maxY - 220 - 12
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            panel.animator().alphaValue = 1
        }
    }

    public func hide() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                self?.panel?.orderOut(nil)
            }
        })
    }
}

struct NudgeCardView: View {
    @ObservedObject var appState: AppState

    private var currentProposal: ScheduleProposal? {
        guard !appState.nudgeProposals.isEmpty else { return nil }
        let idx = min(appState.activeNudgeIndex, appState.nudgeProposals.count - 1)
        return appState.nudgeProposals[idx]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "clock.badge.checkmark.fill")
                    .foregroundStyle(Color.accentColor)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Open Slot Detected")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    if let gap = appState.currentFreeGap {
                        Text("\(formatDuration(gap.durationMinutes)) free until \(gap.end.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    appState.dismissCurrentNudge()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }

            if let proposal = currentProposal {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: proposal.energy.symbolName)
                            .font(.caption)
                            .foregroundStyle(proposal.energy.tintColor)
                        Text(proposal.title)
                            .font(.headline)
                            .lineLimit(2)
                        Spacer()
                        Text(formatDuration(proposal.durationMinutes))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(proposal.energy.tintColor.opacity(0.16), in: Capsule())
                            .foregroundStyle(proposal.energy.tintColor)
                    }

                    HStack(spacing: 6) {
                        Text(proposal.listTitle)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                        if proposal.totalChunks > 1 {
                            Text("• Part \(proposal.chunkIndex)/\(proposal.totalChunks)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        Text("• \(proposal.reason)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(10)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))

                HStack(spacing: 8) {
                    Button {
                        appState.startFocus(on: proposal)
                    } label: {
                        Label("Start Now", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)

                    if appState.nudgeProposals.count > 1 {
                        Button("Next") {
                            appState.cycleNudgeProposal()
                        }
                        .buttonStyle(.bordered)
                    }

                    Menu("Later") {
                        Button("Snooze 5 minutes") { appState.snoozeNudges(minutes: 5) }
                        Button("Snooze 10 minutes") { appState.snoozeNudges(minutes: 10) }
                        Button("Snooze 15 minutes") { appState.snoozeNudges(minutes: 15) }
                        Button("Snooze 30 minutes") { appState.snoozeNudges(minutes: 30) }
                        Button("Snooze 1 hour") { appState.snoozeNudges(minutes: 60) }
                        Divider()
                        Button("Open Planner") {
                            appState.onHideNudgeHUD?()
                            appState.onOpenPlannerWindow?()
                        }
                    }
                    .menuStyle(.borderedButton)
                    .fixedSize()
                }
            } else {
                Text("No matching unscheduled tasks right now.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 360)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .preferredColorScheme(appState.profile.appTheme.colorScheme)
    }
}
