import CoupleKit
import SwiftUI

/// Entry to all measurements on the watch.
struct WatchProbeView: View {
    let probe: WatchProbe

    var body: some View {
        ProbeList {
            Section {
                NavigationLink {
                    HeartRateProbeView(heart: probe.heart)
                } label: {
                    Label(.Probe.heartRateTitle, systemImage: "waveform.path.ecg")
                }
                NavigationLink {
                    HapticProbeView(haptics: probe.haptics)
                } label: {
                    Label(.Probe.hapticsTitle, systemImage: "waveform")
                }
                NavigationLink {
                    PollingProbeView(polling: probe.polling, settings: probe.link.networkSettings)
                } label: {
                    Label(.Probe.networkTitle, systemImage: "network")
                }
                NavigationLink {
                    WakeProbeView(wakes: probe.wakes)
                } label: {
                    Label(.Probe.wakesTitle, systemImage: "moon.zzz")
                }
                NavigationLink {
                    InventoryProbeView(inventory: probe.inventory)
                } label: {
                    Label(.Probe.inventoryTitle, systemImage: "heart.text.square")
                }
                NavigationLink {
                    WatchPushProbeView(push: probe.push)
                } label: {
                    Label(.Probe.pushTitle, systemImage: "bell")
                }
            }
            Section {
                NavigationLink {
                    ProbeLogView(link: probe.link)
                } label: {
                    Label(.Probe.logTitle, systemImage: "doc.plaintext")
                }
            }
        }
        .navigationTitle(Text(.Probe.title))
    }
}
