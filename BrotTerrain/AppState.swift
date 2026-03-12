//
//  AppState.swift
//  BrotTerrain
//

import Foundation
import Observation

// MARK: - Probe Axis

enum ProbeAxis: String, CaseIterable {
    case imaginary = "Im(z₀)"
    case real      = "Re(z₀)"
}

// MARK: - Presets

struct Preset: Identifiable {
    let id   = UUID()
    let label: String
    let cx, cy, r: Double
    let zCenter: Double
    let zRadius: Double

    init(label: String, cx: Double, cy: Double, r: Double,
         zCenter: Double = 0.0, zRadius: Double = 2.0) {
        self.label   = label
        self.cx      = cx;   self.cy      = cy;   self.r       = r
        self.zCenter = zCenter;  self.zRadius = zRadius
    }
}

let kPresets: [Preset] = [
    Preset(label: "Seahorse valley",    cx: -0.74730, cy:  0.10750, r: 0.0100),
    Preset(label: "Elephant valley",    cx:  0.32450, cy:  0.04900, r: 0.0080),
    Preset(label: "Double spiral",      cx: -0.72687, cy:  0.18827, r: 0.0045),
    Preset(label: "Feigenbaum point",   cx: -1.40118, cy:  0.00000, r: 0.0055),
    Preset(label: "Period-4 island",    cx: -1.31070, cy:  0.06540, r: 0.0060),
    Preset(label: "Spiral junction",    cx: -0.74878, cy:  0.06500, r: 0.0040),
    Preset(label: "Siegel boundary",    cx: -0.39054, cy:  0.58752, r: 0.0045),
    Preset(label: "Period-2 arm",       cx: -0.86970, cy:  0.23500, r: 0.0045),
    Preset(label: "Upper cardioid",     cx:  0.27970, cy:  0.53040, r: 0.080),
    Preset(label: "Upper valley",       cx: -0.50400, cy:  0.56300, r: 0.080),
]

// MARK: - AppState

@Observable
final class AppState {

    // Viewport
    var centerX: Double = -0.74730
    var centerY: Double =  0.10750
    var radius:  Double =  0.0100

    // Per-axis display stretch
    var scaleX: Double = 2.0
    var scaleY: Double = 2.0
    var scaleZ: Double = 2.0

    // Target grid density — NX = NY = Int(resolution), NZ scaled proportionally.
    // Progressive rendering fills in detail from level 9 up to this target.
    var resolution: Double = 65

    // Which Julia axis to probe along the Z direction
    var probeAxis: ProbeAxis = .imaginary

    // Z probe range: sample z₀ ∈ [zCenter − zRadius, zCenter + zRadius].
    // Values beyond ±2.0 always escape immediately so are clamped there.
    var zCenter: Double = 0.0
    var zRadius: Double = 2.0

    // UI state
    var status:         String = "Ready"
    var isRendering:    Bool   = false
    var selectedPreset: UUID?  = kPresets.first?.id

    // MARK: Derived grid sizes
    var NX: Int { max(8, Int(resolution)) }
    var NY: Int { max(8, Int(resolution)) }
    var NZ: Int { max(8, Int((resolution * 85.0 / 65.0).rounded())) }

    /// Mandelbrot escape iterations — increases as radius shrinks
    var NM: Int { min(600, max(100, Int((-80.0 * log10(max(radius, 1e-10))).rounded()))) }

    /// Julia orbit iterations (fixed)
    var NJ: Int { 160 }

    // MARK: Actions
    func applyPreset(_ p: Preset) {
        centerX        = p.cx
        centerY        = p.cy
        radius         = p.r
        zCenter        = p.zCenter
        zRadius        = p.zRadius
        selectedPreset = p.id
    }
}
