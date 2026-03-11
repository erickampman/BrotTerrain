//
//  BrotTerrainApp.swift
//  BrotTerrain
//
//  Created by Eric Kampman on 3/11/26.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

@main
struct BrotTerrainApp: App {
    var body: some Scene {
        DocumentGroup(editing: .itemDocument, migrationPlan: BrotTerrainMigrationPlan.self) {
            ContentView()
        }
    }
}

extension UTType {
    static var itemDocument: UTType {
        UTType(importedAs: "com.example.item-document")
    }
}

struct BrotTerrainMigrationPlan: SchemaMigrationPlan {
    static var schemas: [VersionedSchema.Type] = [
        BrotTerrainVersionedSchema.self,
    ]

    static var stages: [MigrationStage] = [
        // Stages of migration between VersionedSchema, if required.
    ]
}

struct BrotTerrainVersionedSchema: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] = [
        Item.self,
    ]
}
