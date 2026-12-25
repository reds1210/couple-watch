import CoupleKit
import SwiftUI

struct HeartRateProbeView: View {
    @Bindable var heart: HeartRateProbe

    var body: some View {
        ProbeList {
            switch heart.phase {
            case .idle:
                Picker(selection: $heart.activity) {
                    Text(.Probe.activityMindAndBody).tag(HeartRateProbe.Activity.mindAndBody)
                    Text(.Probe.activityWalking).tag(HeartRateProbe.Activity.walking)
                } label: {
                    Text(.Probe.activity)
                }
                Button {
                    Task { await heart.start() }
                } label: {
                    Text(.Probe.startTenMinutes)
                }
            case .running:
                HeartRateResults(heart: heart)
                Button(role: .destructive) {
                    heart.stop()
                } label: {
                    Text(.Probe.stop)
                }
            case .deciding:
                HeartRateResults(heart: heart)
                WorkoutDecisionButtons(heart: heart)
            case .finishing:
                HStack {
                    ProgressView().frame(width: 24)
                    Text(.Probe.readingRings)
                }
            }
        }
        .navigationTitle(Text(.Probe.heartRateTitle))
    }
}

/// What to do with the workout that has just been stopped.
struct WorkoutDecisionButtons: View {
    let heart: HeartRateProbe

    var body: some View {
        Button {
            Task { await heart.finish(saving: true) }
        } label: {
            Text(.Probe.saveWorkout)
        }
        Button(role: .destructive) {
            Task { await heart.finish(saving: false) }
        } label: {
            Text(.Probe.discardWorkout)
        }
    }
}

/// Only times and counts. The values themselves do not matter here.
private struct HeartRateResults: View {
    let heart: HeartRateProbe

    var body: some View {
        if let startedAt = heart.startedAt {
            ProbeRow(.Probe.elapsed, Text(startedAt, style: .timer))
        }
        ProbeRow(.Probe.samples, heart.meter.count.formatted())
        ProbeRow(.Probe.longestGap, seconds: heart.meter.longestGap)
        if heart.phase == .running {
            LastSampleRow(heart: heart)
        }
        ProbeRow(.Probe.restarts, heart.meter.restarts.formatted())
    }
}

/// Counts up since the last sample and turns red when the measurement has stopped.
struct LastSampleRow: View {
    let heart: HeartRateProbe

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let silence = heart.meter.silence(at: context.date)
            ProbeRow(.Probe.sinceLastSample, seconds: max(0, silence))
                .foregroundStyle(silence >= SampleGapMeter.stallLimit ? .red : .primary)
        }
    }
}
