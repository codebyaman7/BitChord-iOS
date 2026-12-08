import SwiftUI
import BitChordCore

public struct EqualizerView: View {
    @ObservedObject private var appState = AppState.shared

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Picker("EQ Mode", selection: $appState.eqUseTonePad) {
                    Text("Manual (7-Band)").tag(false)
                    Text("Tone Pad").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                curvePreview

                if appState.eqUseTonePad {
                    tonePadSection
                } else {
                    manualSection
                }
            }
            .padding(.vertical, 16)
        }
        .navigationTitle("Equalizer")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var curvePreview: some View {
        let curve = appState.activeEqCurve
        return Canvas { context, size in
            let points = 48
            var path = Path()
            for i in 0..<points {
                let frac = Double(i) / Double(points - 1)
                let hz = Float(20.0 * pow(1000.0, frac))
                var db: Float = 0
                for idx in 0..<EqLayout.slots.count {
                    db += EqCurve.sectionGainDb(slot: EqLayout.slots[idx], gainDb: curve.gainsDb[idx], q: curve.qs[idx], hz: hz)
                }
                let x = CGFloat(frac) * size.width
                let normalizedY = 0.5 - CGFloat(db / 28.0)
                let y = min(max(normalizedY * size.height, 4), size.height - 4)
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(BitChordTheme.accentRed), lineWidth: 2.5)
        }
        .frame(height: 110)
        .padding(.horizontal, 16)
        .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal)
    }

    private var tonePadSection: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
                    .frame(width: 250, height: 250)

                // Grid lines
                VStack {
                    Spacer()
                    Divider()
                    Spacer()
                }
                .frame(width: 250, height: 250)

                HStack {
                    Spacer()
                    Divider()
                    Spacer()
                }
                .frame(width: 250, height: 250)

                VStack {
                    Text("VOICE / MIDS").font(.caption2.bold()).foregroundColor(.secondary)
                    Spacer()
                    HStack {
                        Text("WARM").font(.caption2.bold()).foregroundColor(.secondary)
                        Spacer()
                        Text("BRIGHT").font(.caption2.bold()).foregroundColor(.secondary)
                    }
                    Spacer()
                    Text("SCOOPED").font(.caption2.bold()).foregroundColor(.secondary)
                }
                .padding(12)
                .frame(width: 250, height: 250)

                Circle()
                    .fill(BitChordTheme.accentRed)
                    .frame(width: 28, height: 28)
                    .shadow(radius: 4)
                    .offset(
                        x: CGFloat(appState.eqToneX) * 20,
                        y: CGFloat(-appState.eqToneY) * 20
                    )
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        let dx = (val.location.x - 125) / 20
                        let dy = -(val.location.y - 125) / 20
                        appState.eqToneX = min(max(Int(dx.rounded()), -EqLayout.toneSteps), EqLayout.toneSteps)
                        appState.eqToneY = min(max(Int(dy.rounded()), -EqLayout.toneSteps), EqLayout.toneSteps)
                    }
            )

            Toggle("Focused Bandwidth", isOn: $appState.eqToneFocused)
                .tint(BitChordTheme.accentRed)
                .padding(.horizontal, 24)

            Button("Center Tone Pad") {
                appState.eqToneX = 0
                appState.eqToneY = 0
            }
            .foregroundColor(BitChordTheme.accentRed)
        }
    }

    private var manualSection: some View {
        VStack(spacing: 16) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(EqualizerPreset.allCases.filter { $0 != .custom }) { preset in
                        Button {
                            appState.eqPreset = preset
                            appState.eqManualBands = preset.bandsDb
                        } label: {
                            Text(preset.rawValue)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    appState.eqPreset == preset ? BitChordTheme.accentRed : Color(UIColor.secondarySystemFill),
                                    in: Capsule()
                                )
                                .foregroundColor(appState.eqPreset == preset ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }

            VStack(spacing: 12) {
                ForEach(0..<EqLayout.manualBandsHz.count, id: \.self) { idx in
                    let hz = EqLayout.manualBandsHz[idx]
                    let label = hz >= 1000 ? "\(Int(hz / 1000)) kHz" : "\(Int(hz)) Hz"
                    HStack {
                        Text(label)
                            .font(.caption.monospacedDigit())
                            .frame(width: 58, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { Double(appState.eqManualBands[idx]) },
                                set: { newVal in
                                    appState.eqManualBands[idx] = Float(newVal)
                                    appState.eqPreset = EqualizerPreset.matching(appState.eqManualBands)
                                }
                            ),
                            in: -12...12,
                            step: 0.5
                        )
                        .tint(BitChordTheme.accentRed)
                        Text(String(format: "%+.1f dB", appState.eqManualBands[idx]))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                            .frame(width: 62, alignment: .trailing)
                    }
                }
            }
            .padding(.horizontal)
        }
    }
}
