//
//  BrotTerrainApp.swift
//  BrotTerrain
//

import SwiftUI

@main
struct BrotTerrainApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup("BrotTerrain") {
            ContentView()
                .environment(appState)
        }
        .defaultSize(width: 1100, height: 750)
    }
}
