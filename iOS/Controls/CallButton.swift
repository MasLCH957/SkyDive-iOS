import AppIntents
import ActivityKit
import SwiftUI
import WidgetKit

// Ported from upstream PallavAg/mobile-dive main (761c0b7)
// iOS/Controls/CallButton.swift, renamed Mobile Dive -> SkyDive.
// Source-only in this fork: no target in iOS/project.yml references this
// directory and Tools/prepare.sh does not copy it, so it cannot affect the
// free-sideload build. See README.md in this directory for the assessment,
// signing risks and the exact steps to enable it.
@main struct SkyDiveControls: WidgetBundle {
    var body: some Widget {
        CallButton()
        CallActivityWidget()
    }
}

private struct CallActivityWidget: Widget {
    private var icon: some View {
        Image(.skydive).foregroundStyle(.cyan)
    }

    private var stop: some View {
        Button(intent: DiveControlIntent(.stop)) {
            Label("Stop", systemImage: "stop.fill").font(.headline)
        }.buttonStyle(.borderedProminent).tint(.red)
    }

    @ViewBuilder private func status(_ state: DiveCallAttributes.ContentState) -> some View {
        if let start = state.connectedAt {
            Text(start, style: .timer).monospacedDigit()
        } else {
            Text("Connecting…")
        }
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DiveCallAttributes.self) { context in
            HStack(spacing: 14) {
                icon.font(.title)
                VStack(alignment: .leading, spacing: 3) {
                    Text("SkyDive").font(.headline)
                    status(context.state).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                stop
            }.padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("SkyDive").font(.headline)
                        status(context.state).font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.trailing) { stop }
            } compactLeading: { icon } compactTrailing: {
                if let start = context.state.connectedAt {
                    Text(start, style: .timer).monospacedDigit().font(.caption).frame(width: 44)
                } else {
                    Image(systemName: "ellipsis")
                }
            } minimal: { icon }
        }
    }
}

struct CallButton: ControlWidget {
    struct Provider: ControlValueProvider {
        var previewValue: CallControl { .idle }
        func currentValue() async throws -> CallControl { .read() }
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: CallControl.kind, provider: Provider()) { phase in
            ControlWidgetButton(action: DiveControlIntent(phase.action)) {
                switch phase {
                case .idle: Label("Start a Call", image: .skydive)
                case .starting: Label("Cancel Start", systemImage: "xmark.circle.fill")
                case .live: Label("Stop Call", systemImage: "stop.circle.fill")
                case .stopping: Label("Ending Call…", systemImage: "hourglass")
                }
            }
            .tint(phase == .stopping ? .orange : phase == .live ? .red : .cyan)
        }
        .displayName("SkyDive")
        .description("Start or end a SkyDive call.")
    }
}
