//
//  BrotSceneView.swift
//  BrotTerrain
//
//  NSViewRepresentable wrapper around SCNView.
//  The Coordinator drives progressive multi-pass refinement:
//    pass 0 :  9 corners/axis  →  8 cubes   (instant preview)
//    pass 1 : 17 corners/axis  → 16 cubes
//    pass 2 : 33 corners/axis  → 32 cubes
//    pass 3 : 65 corners/axis  → 64 cubes
//    …
//    pass k : 2^(k+3)+1 corners/axis  (each pass doubles the cube count)
//  Stops when the target resolution is reached; a new rebuild cancels any
//  in-flight passes via a generation counter.
//

import SwiftUI
import SceneKit

struct BrotSceneView: NSViewRepresentable {
    var state: AppState

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero, options: nil)
        view.scene              = buildBaseScene()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode   = .multisampling4X
        view.backgroundColor    = NSColor(calibratedRed: 0.004, green: 0.031, blue: 0.063, alpha: 1)

        context.coordinator.scnView = view
        context.coordinator.scheduleRebuild(state: state)
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        context.coordinator.scheduleRebuild(state: state)
    }

    // MARK: - Base scene (lights + axes; surfaces are added/replaced by Coordinator)

    private func buildBaseScene() -> SCNScene {
        let scene = SCNScene()

        // Camera
        let cam = SCNCamera(); cam.zFar = 200
        let camNode = SCNNode(); camNode.camera = cam
        camNode.position = SCNVector3(0, 0, 9)
        scene.rootNode.addChildNode(camNode)

        // Ambient
        let amb = SCNLight(); amb.type = .ambient
        amb.color = NSColor(calibratedRed: 0.19, green: 0.25, blue: 0.38, alpha: 1)
        amb.intensity = 500
        let ambNode = SCNNode(); ambNode.light = amb
        scene.rootNode.addChildNode(ambNode)

        // Key light
        let key = SCNLight(); key.type = .directional
        key.color = NSColor.white; key.intensity = 900
        let keyNode = SCNNode(); keyNode.light = key
        keyNode.position = SCNVector3(2, 3, 4)
        scene.rootNode.addChildNode(keyNode)

        // Fill light
        let fill = SCNLight(); fill.type = .directional
        fill.color = NSColor(calibratedRed: 0.53, green: 0.60, blue: 0.73, alpha: 1)
        fill.intensity = 400
        let fillNode = SCNNode(); fillNode.light = fill
        fillNode.position = SCNVector3(-3, -1, 1)
        scene.rootNode.addChildNode(fillNode)

        // Axes
        scene.rootNode.addChildNode(
            axisLine(SCNVector3(-1.8,0,0), SCNVector3(1.8,0,0),
                     NSColor(calibratedRed:1,green:0.2,blue:0.2,alpha:1)))
        scene.rootNode.addChildNode(
            axisLine(SCNVector3(0,-1.8,0), SCNVector3(0,1.8,0),
                     NSColor(calibratedRed:0.2,green:0.9,blue:0.2,alpha:1)))
        scene.rootNode.addChildNode(
            axisLine(SCNVector3(0,0,-2.9), SCNVector3(0,0,2.9),
                     NSColor(calibratedRed:0.3,green:0.5,blue:1.0,alpha:1)))

        // Labels
        scene.rootNode.addChildNode(
            axisLabel("Re(c)",  SCNVector3(2.0, 0.18, 0),
                      NSColor(calibratedRed:1,green:0.35,blue:0.35,alpha:1)))
        scene.rootNode.addChildNode(
            axisLabel("Im(c)",  SCNVector3(0.18, 2.0, 0),
                      NSColor(calibratedRed:0.35,green:1,blue:0.35,alpha:1)))
        let zLabel = axisLabel("Im(z₀)", SCNVector3(0.18, 0.18, 3.1),
                               NSColor(calibratedRed:0.5,green:0.6,blue:1.0,alpha:1))
        zLabel.name = "zAxisLabel"
        scene.rootNode.addChildNode(zLabel)

        return scene
    }

    private func axisLine(_ a: SCNVector3, _ b: SCNVector3, _ color: NSColor) -> SCNNode {
        let src = SCNGeometrySource(vertices: [a, b])
        var idx: [Int32] = [0, 1]
        let dat = Data(bytes: &idx, count: 8)
        let el  = SCNGeometryElement(data: dat, primitiveType: .line,
                                     primitiveCount: 1, bytesPerIndex: 4)
        let geo = SCNGeometry(sources: [src], elements: [el])
        geo.firstMaterial?.diffuse.contents  = color
        geo.firstMaterial?.emission.contents = color
        geo.firstMaterial?.lightingModel     = .constant
        return SCNNode(geometry: geo)
    }

    private func axisLabel(_ text: String, _ pos: SCNVector3, _ color: NSColor) -> SCNNode {
        let t = SCNText(string: text, extrusionDepth: 0)
        t.font     = NSFont.monospacedSystemFont(ofSize: 0.28, weight: .bold)
        t.flatness = 0.08
        t.firstMaterial?.diffuse.contents  = color
        t.firstMaterial?.emission.contents = color
        t.firstMaterial?.lightingModel     = .constant
        let n = SCNNode(geometry: t)
        n.scale = SCNVector3(0.55, 0.55, 0.55); n.position = pos
        return n
    }

    // MARK: - Coordinator

    final class Coordinator {
        var scnView:      SCNView?
        var surfaceNodes: [SCNNode] = []
        var workItem:     DispatchWorkItem?

        // Incremented on the main thread whenever a new rebuild is requested.
        // The background pass reads this; if it no longer matches, the pass aborts.
        var currentGen = 0

        // MARK: Public entry

        func scheduleRebuild(state: AppState) {
            workItem?.cancel()
            currentGen += 1
            let myGen = currentGen

            // Snapshot all parameters on the main thread before going async.
            let p = SurfaceParams(
                centerX: state.centerX,
                centerY: state.centerY,
                radius:  state.radius,
                NX: state.NX, NY: state.NY, NZ: state.NZ,
                NM: state.NM, NJ: state.NJ,
                scaleX: state.scaleX, scaleY: state.scaleY, scaleZ: state.scaleZ,
                probeReal: state.probeAxis == .real,
                zCenter: state.zCenter, zRadius: state.zRadius
            )

                state.isRendering = true

            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    self?.runProgressive(params: p, gen: myGen, state: state)
                }
            }
            workItem = item
            // Short debounce so rapid slider drags don't flood the queue.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
        }

        // MARK: Progressive passes

        /// Builds levels 9→17→33→… up to params.NX, updating the scene after each.
        private func runProgressive(params p: SurfaceParams, gen: Int, state: AppState) {
            let levels = progressiveLevels(target: p.NX)

            for (idx, nx) in levels.enumerated() {

                // Abort if superseded
                guard gen == currentGen else { return }

                let nz = max(9, Int((Double(nx) * 85.0 / 65.0).rounded()))
                let levelParams = SurfaceParams(
                    centerX: p.centerX, centerY: p.centerY, radius: p.radius,
                    NX: nx, NY: nx, NZ: nz,
                    NM: p.NM, NJ: p.NJ,
                    scaleX: p.scaleX, scaleY: p.scaleY, scaleZ: p.scaleZ,
                    probeReal: p.probeReal,
                    zCenter: p.zCenter, zRadius: p.zRadius
                )

                let (gold, cyan) = buildSurface(levelParams)

                guard gen == currentGen else { return }

                let triCount = (gold.count + cyan.count) / 9
                let isLast   = idx == levels.count - 1
                let axisLabel = p.probeReal ? "Re(z₀)" : "Im(z₀)"

                DispatchQueue.main.async { [weak self] in
                    guard let self, gen == self.currentGen,
                          let view = self.scnView else { return }

                    self.applySurface(gold: gold, cyan: cyan, axisLabel: axisLabel, to: view)

                    if isLast {
                        state.isRendering = false
                        state.status = triCount > 0
                            ? "\(triCount.formatted()) tris · \(nx)×\(nx)×\(nz)"
                            : "No surface in viewport — try a different location"
                    } else {
                        state.status = "Pass \(idx + 1)/\(levels.count) · \(nx)×\(nx)×\(nz)…"
                    }
                }
            }
        }

        /// Produces the sequence 9, 17, 33, 65, 129, 257, …
        /// Each step doubles the cube count (corners = 2·prev - 1).
        /// The target is always the last entry.
        private func progressiveLevels(target: Int) -> [Int] {
            var levels = [Int]()
            var n = 9
            while n < target {
                levels.append(n)
                n = n * 2 - 1
            }
            levels.append(target)
            return levels
        }

        // MARK: Scene update

        private func applySurface(gold: [Float], cyan: [Float], axisLabel: String, to view: SCNView) {
            surfaceNodes.forEach { $0.removeFromParentNode() }
            surfaceNodes.removeAll()

            // Update Z axis label text to reflect current probe axis
            if let labelNode = view.scene?.rootNode.childNode(withName: "zAxisLabel", recursively: false),
               let text = labelNode.geometry as? SCNText {
                text.string = axisLabel
            }

            if let n = makeMeshNode(
                verts: gold,
                color:    NSColor(calibratedRed: 1.00, green: 0.67, blue: 0.13, alpha: 1),
                emissive: NSColor(calibratedRed: 0.13, green: 0.07, blue: 0.00, alpha: 1)) {
                view.scene?.rootNode.addChildNode(n); surfaceNodes.append(n)
            }
            if let n = makeMeshNode(
                verts: cyan,
                color:    NSColor(calibratedRed: 0.13, green: 0.67, blue: 0.87, alpha: 1),
                emissive: NSColor(calibratedRed: 0.00, green: 0.07, blue: 0.13, alpha: 1)) {
                view.scene?.rootNode.addChildNode(n); surfaceNodes.append(n)
            }
        }

        // MARK: Mesh construction

        private func makeMeshNode(verts: [Float],
                                   color: NSColor,
                                   emissive: NSColor) -> SCNNode? {
            guard verts.count >= 9 else { return nil }
            let nVerts = verts.count / 3

            // Positions
            let vertData = verts.withUnsafeBytes { Data($0) }
            let vertSrc  = SCNGeometrySource(
                data: vertData, semantic: .vertex,
                vectorCount: nVerts, usesFloatComponents: true,
                componentsPerVector: 3, bytesPerComponent: 4,
                dataOffset: 0, dataStride: 12)

            // Flat per-face normals (same normal for all 3 vertices of a triangle)
            var normals = [Float](repeating: 0, count: verts.count)
            for tri in stride(from: 0, to: nVerts, by: 3) {
                let b  = tri * 3
                let ax = verts[b],      ay = verts[b+1], az = verts[b+2]
                let ex = verts[b+3]-ax, ey = verts[b+4]-ay, ez = verts[b+5]-az
                let fx = verts[b+6]-ax, fy = verts[b+7]-ay, fz = verts[b+8]-az
                var nx = ey*fz - ez*fy
                var ny = ez*fx - ex*fz
                var nz = ex*fy - ey*fx
                let len = sqrt(nx*nx + ny*ny + nz*nz)
                if len > 1e-10 { nx /= len; ny /= len; nz /= len }
                normals[b]   = nx; normals[b+1] = ny; normals[b+2] = nz
                normals[b+3] = nx; normals[b+4] = ny; normals[b+5] = nz
                normals[b+6] = nx; normals[b+7] = ny; normals[b+8] = nz
            }
            let normData = normals.withUnsafeBytes { Data($0) }
            let normSrc  = SCNGeometrySource(
                data: normData, semantic: .normal,
                vectorCount: nVerts, usesFloatComponents: true,
                componentsPerVector: 3, bytesPerComponent: 4,
                dataOffset: 0, dataStride: 12)

            // Sequential index element
            let indices  = (0 ..< Int32(nVerts)).map { $0 }
            let idxData  = indices.withUnsafeBytes { Data($0) }
            let element  = SCNGeometryElement(
                data: idxData, primitiveType: .triangles,
                primitiveCount: nVerts / 3, bytesPerIndex: 4)

            let geo = SCNGeometry(sources: [vertSrc, normSrc], elements: [element])
            let mat = SCNMaterial()
            mat.diffuse.contents  = color
            mat.emission.contents = emissive
            mat.shininess         = 0.7
            mat.isDoubleSided     = true
            geo.materials         = [mat]

            return SCNNode(geometry: geo)
        }
    }
}
