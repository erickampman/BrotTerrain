//
//  ContentView.swift
//  BrotTerrain
//

import SwiftUI

// MARK: - Root

struct ContentView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        NavigationSplitView {
            SidebarView(state: state)
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            BrotSceneView(state: state)
                .ignoresSafeArea()
        }
    }
}

// MARK: - Sidebar
//
// Uses @Bindable so slider/field bindings like $state.scaleX compile cleanly.

struct SidebarView: View {
    @Bindable var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {

                sectionHeader("PRESETS")
                presetList

                Divider().padding(.vertical, 8)

                sectionHeader("AXIS SCALE")
                VStack(spacing: 8) {
                    ScaleSliderRow(label: "X", value: $state.scaleX)
                    ScaleSliderRow(label: "Y", value: $state.scaleY)
                    ScaleSliderRow(label: "Z", value: $state.scaleZ)
                    Button("Reset") {
                        state.scaleX = 1; state.scaleY = 1; state.scaleZ = 1
                    }
                    .font(.system(size: 10))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.horizontal, 12)

                Divider().padding(.vertical, 8)

                sectionHeader("PROBE AXIS")
                Picker("", selection: $state.probeAxis) {
                    ForEach(ProbeAxis.allCases, id: \.self) { axis in
                        Text(axis.rawValue).tag(axis)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)

                Divider().padding(.vertical, 8)

                sectionHeader("Z PROBE RANGE")
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Text("Center")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .frame(width: 44, alignment: .leading)
                        Slider(value: $state.zCenter, in: -2.0...2.0)
                        Text(String(format: "%+.2f", state.zCenter))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                    HStack(spacing: 8) {
                        Text("Radius")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .frame(width: 44, alignment: .leading)
                        Slider(value: $state.zRadius, in: 0.05...2.0)
                        Text(String(format: "%.2f", state.zRadius))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                    HStack {
                        let tA = max(-2.0, state.zCenter - state.zRadius)
                        let tB = min( 2.0, state.zCenter + state.zRadius)
                        Text(String(format: "t ∈ [%.2f, %.2f]", tA, tB))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Reset") {
                            state.zCenter = 0.0
                            state.zRadius = 2.0
                        }
                        .font(.system(size: 10))
                    }
                }
                .padding(.horizontal, 12)

                Divider().padding(.vertical, 8)

                sectionHeader("RESOLUTION")
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Slider(value: $state.resolution, in: 17...513, step: 1)
                        Text("\(state.NX)×\(state.NY)×\(state.NZ)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 72, alignment: .trailing)
                    }
                    // Show the progressive pass sequence for the current target
                    Text("Passes: \(passSequence(target: state.NX))")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)

                Divider().padding(.vertical, 8)

                sectionHeader("LEGEND")
                VStack(alignment: .leading, spacing: 5) {
                    LegendRow(color: Color(red: 1.0, green: 0.67, blue: 0.13),
                              label: "c inside Mandelbrot set")
                    LegendRow(color: Color(red: 0.13, green: 0.67, blue: 0.87),
                              label: "c outside, Julia bounded")
                    Text("Surface = boundary of bounded Julia region along \(state.probeAxis.rawValue)")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 12)

                Divider().padding(.vertical, 8)

                HStack(alignment: .center, spacing: 6) {
                    if state.isRendering {
                        ProgressView()
                            .scaleEffect(0.55)
                            .frame(width: 12, height: 12)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.system(size: 12))
                    }
                    Text(state.status)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
                .animation(.easeInOut(duration: 0.2), value: state.isRendering)
            }
        }
        .background(Color(NSColor.controlBackgroundColor))
    }

    // MARK: Preset list

    private var presetList: some View {
        VStack(spacing: 0) {
            ForEach(kPresets) { preset in
                Button { state.applyPreset(preset) } label: {
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(state.selectedPreset == preset.id
                                  ? Color.accentColor : Color.clear)
                            .frame(width: 3)
                        Text(preset.label)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(state.selectedPreset == preset.id
                                             ? Color.primary : Color.secondary)
                            .padding(.vertical, 5)
                            .padding(.horizontal, 10)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Helpers

    /// e.g. target=65 → "9 → 17 → 33 → 65"
    private func passSequence(target: Int) -> String {
        var levels = [Int](); var n = 9
        while n < target { levels.append(n); n = n * 2 - 1 }
        levels.append(target)
        return levels.map { String($0) }.joined(separator: " → ")
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 9, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }
}

// MARK: - Reusable sub-views

private struct ScaleSliderRow: View {
    let label: String
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .frame(width: 16, alignment: .leading)
            Slider(value: $value, in: 0.25...4.0)
            Text(String(format: "%.2f×", value))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
        }
    }
}

private struct LegendRow: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    ContentView()
        .environment(AppState())
}
