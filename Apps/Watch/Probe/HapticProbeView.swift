import SwiftUI

struct HapticProbeView: View {
    @Bindable var haptics: HapticProbe

    var body: some View {
        List {
            Section(.Probe.beatSection) {
                Stepper(value: $haptics.bpm, in: HapticProbe.bpmRange, step: 4) {
                    Text(.Probe.beatsPerMinute(value: Int(haptics.bpm).formatted()))
                        .monospacedDigit()
                }
                Picker(selection: $haptics.beatType) {
                    ForEach(HapticProbe.types.indices, id: \.self) { index in
                        Text(verbatim: HapticProbe.types[index].name).tag(index)
                    }
                } label: {
                    Text(.Probe.hapticType)
                }
                Button {
                    haptics.toggleBeat()
                } label: {
                    Text(haptics.isBeating ? .Probe.stopBeat : .Probe.startBeat)
                }
                .tint(haptics.isBeating ? .red : .accentColor)
                ProbeRow(.Probe.beats, haptics.beats.formatted())
                ProbeRow(.Probe.samplesDuringBeat, haptics.samplesDuringBeat.formatted())
                if haptics.heart.phase == .running {
                    LastSampleRow(heart: haptics.heart)
                }
            }
            Section(.Probe.sessionSection) {
                Toggle(isOn: workout) { Text(.Probe.workoutSession) }
                    .disabled(haptics.heart.phase != .idle && haptics.heart.phase != .running)
                Toggle(isOn: mindfulness) { Text(.Probe.mindfulnessSession) }
            }
            Section(.Probe.verdictSection) {
                Button { haptics.recordVerdict(felt: true) } label: { Text(.Probe.verdictFelt) }
                Button { haptics.recordVerdict(felt: false) } label: { Text(.Probe.verdictNotFelt) }
            }
            Section(.Probe.singleHapticSection) {
                ForEach(HapticProbe.types.indices, id: \.self) { index in
                    Button {
                        haptics.play(index)
                    } label: {
                        Text(verbatim: HapticProbe.types[index].name)
                            .font(.footnote)
                    }
                }
            }
        }
        .navigationTitle(Text(.Probe.hapticsTitle))
    }

    private var workout: Binding<Bool> {
        Binding {
            haptics.heart.phase == .running
        } set: { isOn in
            if isOn {
                Task { await haptics.heart.start() }
            } else {
                haptics.heart.stop()
            }
        }
    }

    private var mindfulness: Binding<Bool> {
        Binding {
            haptics.mindfulness.isRunning
        } set: { _ in
            haptics.mindfulness.toggle()
        }
    }
}
