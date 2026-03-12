//
//  MathCore.swift
//  BrotTerrain
//
//  Orbit function, marching-cubes tables, and voxel → surface builder.
//

import Foundation

// MARK: - Orbit

/// Iterates z ↦ z² + c starting from (zr, zi).
/// Returns the escape iteration index, or -1 if still bounded after `n` steps.
func juliaOrbit(_ zr: Double, _ zi: Double, _ cr: Double, _ ci: Double, _ n: Int) -> Int {
    var x = zr, y = zi
    for k in 0 ..< n {
        let x2 = x * x, y2 = y * y
        if x2 + y2 > 4.0 { return k }
        let nx = x2 - y2 + cr
        y = 2.0 * x * y + ci
        x = nx
    }
    return -1
}

// MARK: - Surface Parameters

struct SurfaceParams {
    let centerX, centerY, radius: Double
    let NX, NY, NZ, NM, NJ: Int
    let scaleX, scaleY, scaleZ: Double
    let probeReal: Bool          // true = z₀ = t (real axis),  false = z₀ = i·t (imaginary axis)
    let zCenter:  Double         // centre of z₀ sampling range
    let zRadius:  Double         // half-width;  effective range clamped to ±2.0
}

// MARK: - Surface Builder

/// Fills the voxel grid and runs marching cubes.
/// Returns (goldVerts, cyanVerts) as flat [Float] arrays; every 9 floats = one triangle.
func buildSurface(_ p: SurfaceParams) -> (gold: [Float], cyan: [Float]) {
    // Viewport bounds (square aspect — SceneKit camera handles the rest)
    let cxA = p.centerX - p.radius,  cxB = p.centerX + p.radius
    let cyA = p.centerY - p.radius,  cyB = p.centerY + p.radius
    // Z range clamped to ±2.0 (|z₀| > 2 escapes on iteration 0)
    let tA  = max(-2.0, p.zCenter - p.zRadius)
    let tB  = min( 2.0, p.zCenter + p.zRadius)
    let dX  = cxB - cxA,  dY = cyB - cyA,  dZ = max(tB - tA, 1e-6)
    let NX  = p.NX, NY = p.NY, NZ = p.NZ

    // Axis normalisation: each axis → [−1.5, +1.5] in X/Y, [−2.75, +2.75] in Z,
    // then stretched by the user's per-axis scale multipliers.
    let sx = 3.0 * p.scaleX / dX,  ox = -(cxA + cxB) * 0.5 * sx
    let sy = 3.0 * p.scaleY / dY,  oy = -(cyA + cyB) * 0.5 * sy
    let sz = 5.5 * p.scaleZ / dZ,  oz = -(tA  + tB)  * 0.5 * sz

    func toWorld(_ ix: Int, _ iy: Int, _ iz: Int) -> SIMD3<Float> {
        let wx = (cxA + Double(ix) / Double(NX - 1) * dX) * sx + ox
        let wy = (cyA + Double(iy) / Double(NY - 1) * dY) * sy + oy
        let wz = (tA  + Double(iz) / Double(NZ - 1) * dZ) * sz + oz
        return SIMD3<Float>(Float(wx), Float(wy), Float(wz))
    }

    // Fill voxels: 1 = Julia orbit bounded, 0 = escaping
    var vox    = [UInt8](repeating: 0, count: NX * NY * NZ)
    var mandel = [UInt8](repeating: 0, count: NX * NY)

    for ix in 0 ..< NX {
        let cr = cxA + Double(ix) / Double(NX - 1) * dX
        for iy in 0 ..< NY {
            let ci = cyA + Double(iy) / Double(NY - 1) * dY
            mandel[ix * NY + iy] = juliaOrbit(0, 0, cr, ci, p.NM) < 0 ? 1 : 0
            for iz in 0 ..< NZ {
                let t = tA + Double(iz) / Double(NZ - 1) * dZ
                vox[ix * NY * NZ + iy * NZ + iz] =
                    juliaOrbit(p.probeReal ? t : 0,
                               p.probeReal ? 0 : t,
                               cr, ci, p.NJ) < 0 ? 1 : 0
            }
        }
    }

    let gold = boxExtract(vox: vox, mandel: mandel, NX: NX, NY: NY, NZ: NZ, toWorld: toWorld)
    let cyan = mcExtract (vox: vox, mandel: mandel, NX: NX, NY: NY, NZ: NZ, toWorld: toWorld)
    return (gold: gold, cyan: cyan)
}

// MARK: - Box Face Extraction  (Mandelbrot-interior voxels)
//
// Each voxel cell (ix, iy, iz) where mandel[ix,iy]==1 AND vox[ix,iy,iz]==1 is
// rendered as a solid cube.  Only the six faces that are *not* shared with
// another gold-filled cell are emitted, giving crisp voxel-aligned boundaries
// with no wasted interior geometry.

private func boxExtract(
    vox: [UInt8], mandel: [UInt8],
    NX: Int, NY: Int, NZ: Int,
    toWorld: (Int, Int, Int) -> SIMD3<Float>
) -> [Float] {

    // Returns true when the cell at (ix,iy,iz) is gold-filled.
    // Cell indices are 0 ..< N-1 on each axis.
    func filled(_ ix: Int, _ iy: Int, _ iz: Int) -> Bool {
        guard ix >= 0 && ix < NX-1 &&
              iy >= 0 && iy < NY-1 &&
              iz >= 0 && iz < NZ-1 else { return false }
        return mandel[ix * NY      + iy         ] != 0 &&
               vox  [ix * NY * NZ + iy * NZ + iz] != 0
    }

    var verts = [Float]()
    verts.reserveCapacity(NX * NY * NZ * 4)

    // Append one triangle (9 floats).
    @inline(__always)
    func tri(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
        verts.append(a.x); verts.append(a.y); verts.append(a.z)
        verts.append(b.x); verts.append(b.y); verts.append(b.z)
        verts.append(c.x); verts.append(c.y); verts.append(c.z)
    }

    // Append one quad as two triangles (winding chosen so cross-product normals
    // point outward for each face, consistent with makeMeshNode's normal calc).
    @inline(__always)
    func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>,
              _ c: SIMD3<Float>, _ d: SIMD3<Float>) {
        tri(a, b, c); tri(a, c, d)
    }

    for ix in 0 ..< NX-1 {
        for iy in 0 ..< NY-1 {
            guard mandel[ix * NY + iy] != 0 else { continue }
            for iz in 0 ..< NZ-1 {
                guard vox[ix * NY * NZ + iy * NZ + iz] != 0 else { continue }

                // Eight corners of this voxel cell.
                let p000 = toWorld(ix,   iy,   iz  )
                let p100 = toWorld(ix+1, iy,   iz  )
                let p010 = toWorld(ix,   iy+1, iz  )
                let p110 = toWorld(ix+1, iy+1, iz  )
                let p001 = toWorld(ix,   iy,   iz+1)
                let p101 = toWorld(ix+1, iy,   iz+1)
                let p011 = toWorld(ix,   iy+1, iz+1)
                let p111 = toWorld(ix+1, iy+1, iz+1)

                // Emit each of the six faces only when the adjacent cell is not
                // also gold-filled (i.e. the face is on an exposed boundary).
                if !filled(ix-1, iy,   iz  ) { face(p000, p001, p011, p010) } // −X
                if !filled(ix+1, iy,   iz  ) { face(p100, p110, p111, p101) } // +X
                if !filled(ix,   iy-1, iz  ) { face(p000, p100, p101, p001) } // −Y
                if !filled(ix,   iy+1, iz  ) { face(p010, p011, p111, p110) } // +Y
                if !filled(ix,   iy,   iz-1) { face(p000, p010, p110, p100) } // −Z
                if !filled(ix,   iy,   iz+1) { face(p001, p101, p111, p011) } // +Z
            }
        }
    }
    return verts
}

// MARK: - Marching Cubes
//
// Lorensen-Cline corner layout:
//       7──6        0=(0,0,0)  1=(1,0,0)  2=(1,1,0)  3=(0,1,0)
//      /│ /│        4=(0,0,1)  5=(1,0,1)  6=(1,1,1)  7=(0,1,1)
//     4──5 │
//     │ 3─│2        Edges: 0=0-1  1=1-2  2=2-3  3=3-0
//     │/  │/                4=4-5  5=5-6  6=6-7  7=7-4
//     0──1                  8=0-4  9=1-5 10=2-6 11=3-7

private let MC_EDGE: [UInt16] = [
    0x000,0x109,0x203,0x30a,0x406,0x50f,0x605,0x70c,0x80c,0x905,0xa0f,0xb06,0xc0a,0xd03,0xe09,0xf00,
    0x190,0x099,0x393,0x29a,0x596,0x49f,0x795,0x69c,0x99c,0x895,0xb9f,0xa96,0xd9a,0xc93,0xf99,0xe90,
    0x230,0x339,0x033,0x13a,0x636,0x73f,0x435,0x53c,0xa3c,0xb35,0x83f,0x936,0xe3a,0xf33,0xc39,0xd30,
    0x3a0,0x2a9,0x1a3,0x0aa,0x7a6,0x6af,0x5a5,0x4ac,0xbac,0xaa5,0x9af,0x8a6,0xfaa,0xea3,0xda9,0xca0,
    0x460,0x569,0x663,0x76a,0x066,0x16f,0x265,0x36c,0xc6c,0xd65,0xe6f,0xf66,0x86a,0x963,0xa69,0xb60,
    0x5f0,0x4f9,0x7f3,0x6fa,0x1f6,0x0ff,0x3f5,0x2fc,0xdfc,0xcf5,0xfff,0xef6,0x9fa,0x8f3,0xbf9,0xaf0,
    0x650,0x759,0x453,0x55a,0x256,0x35f,0x055,0x15c,0xe5c,0xf55,0xc5f,0xd56,0xa5a,0xb53,0x859,0x950,
    0x7c0,0x6c9,0x5c3,0x4ca,0x3c6,0x2cf,0x1c5,0x0cc,0xfcc,0xec5,0xdcf,0xcc6,0xbca,0xac3,0x9c9,0x8c0,
    0x8c0,0x9c9,0xac3,0xbca,0xcc6,0xdcf,0xec5,0xfcc,0x0cc,0x1c5,0x2cf,0x3c6,0x4ca,0x5c3,0x6c9,0x7c0,
    0x950,0x859,0xb53,0xa5a,0xd56,0xc5f,0xf55,0xe5c,0x15c,0x055,0x35f,0x256,0x55a,0x453,0x759,0x650,
    0xaf0,0xbf9,0x8f3,0x9fa,0xef6,0xfff,0xcf5,0xdfc,0x2fc,0x3f5,0x0ff,0x1f6,0x6fa,0x7f3,0x4f9,0x5f0,
    0xb60,0xa69,0x963,0x86a,0xf66,0xe6f,0xd65,0xc6c,0x36c,0x265,0x16f,0x066,0x76a,0x663,0x569,0x460,
    0xca0,0xda9,0xea3,0xfaa,0x8a6,0x9af,0xaa5,0xbac,0x4ac,0x5a5,0x6af,0x7a6,0x0aa,0x1a3,0x2a9,0x3a0,
    0xd30,0xc39,0xf33,0xe3a,0x936,0x83f,0xb35,0xa3c,0x53c,0x435,0x73f,0x636,0x13a,0x033,0x339,0x230,
    0xe90,0xf99,0xc93,0xd9a,0xa96,0xb9f,0x895,0x99c,0x69c,0x795,0x49f,0x596,0x29a,0x393,0x099,0x190,
    0xf00,0xe09,0xd03,0xc0a,0xb06,0xa0f,0x905,0x80c,0x70c,0x605,0x50f,0x406,0x30a,0x203,0x109,0x000,
]

private let MC_TRI: [[Int]] = [
    [],
    [0,8,3],[0,1,9],[1,8,3,9,8,1],[1,2,10],[0,8,3,1,2,10],[9,2,10,0,2,9],
    [2,8,3,2,10,8,10,9,8],[3,11,2],[0,11,2,8,11,0],[1,9,0,2,3,11],
    [1,11,2,1,9,11,9,8,11],[3,10,1,11,10,3],[0,10,1,0,8,10,8,11,10],
    [3,9,0,3,11,9,11,10,9],[9,8,10,10,8,11],
    [4,7,8],[4,3,0,7,3,4],[0,1,9,8,4,7],[4,1,9,4,7,1,7,3,1],
    [1,2,10,8,4,7],[3,4,7,3,0,4,1,2,10],[9,2,10,9,0,2,8,4,7],
    [2,10,9,2,9,7,2,7,3,7,9,4],[8,4,7,3,11,2],[11,4,7,11,2,4,2,0,4],
    [9,0,1,8,4,7,2,3,11],[4,7,11,9,4,11,9,11,2,9,2,1],
    [3,10,1,3,11,10,7,8,4],[1,11,10,1,4,11,1,0,4,7,11,4],
    [4,7,8,9,0,11,9,11,10,11,0,3],[4,7,11,4,11,9,9,11,10],
    [9,5,4],[9,5,4,0,8,3],[0,5,4,1,5,0],[8,5,4,8,3,5,3,1,5],
    [1,2,10,9,5,4],[3,0,8,1,2,10,4,9,5],[5,2,10,5,4,2,4,0,2],
    [2,10,5,3,2,5,3,5,4,3,4,8],[9,5,4,2,3,11],[0,11,2,0,8,11,4,9,5],
    [0,5,4,0,1,5,2,3,11],[2,1,5,2,5,8,2,8,11,4,8,5],
    [10,3,11,10,1,3,9,5,4],[4,9,5,0,8,1,8,10,1,8,11,10],
    [5,4,0,5,0,11,5,11,10,11,0,3],[5,4,8,5,8,10,10,8,11],
    [9,7,8,5,7,9],[9,3,0,9,5,3,5,7,3],[0,7,8,0,1,7,1,5,7],[1,5,3,3,5,7],
    [9,7,8,9,5,7,10,1,2],[10,1,2,9,5,0,5,3,0,5,7,3],
    [8,0,2,8,2,5,8,5,7,10,5,2],[2,10,5,2,5,3,3,5,7],
    [7,9,5,7,8,9,3,11,2],[9,5,7,9,7,2,9,2,0,2,7,11],
    [2,3,11,0,1,8,1,7,8,1,5,7],[11,2,1,11,1,7,7,1,5],
    [9,5,8,8,5,7,10,1,3,10,3,11],[5,7,0,5,0,9,7,11,0,1,0,10,11,10,0],
    [11,10,0,11,0,3,10,5,0,8,0,7,5,7,0],[11,10,5,7,11,5],
    [10,6,5],[0,8,3,5,10,6],[9,0,1,5,10,6],[1,8,3,1,9,8,5,10,6],
    [1,6,5,2,6,1],[1,6,5,1,2,6,3,0,8],[9,6,5,9,0,6,0,2,6],
    [5,9,8,5,8,2,5,2,6,3,2,8],[2,3,11,10,6,5],[11,0,8,11,2,0,10,6,5],
    [0,1,9,2,3,11,5,10,6],[5,10,6,1,9,2,9,11,2,9,8,11],
    [6,3,11,6,5,3,5,1,3],[0,8,11,0,11,5,0,5,1,5,11,6],
    [3,11,6,0,3,6,0,6,5,0,5,9],[6,5,9,6,9,11,11,9,8],
    [5,10,6,4,7,8],[4,3,0,4,7,3,6,5,10],[1,9,0,5,10,6,8,4,7],
    [10,6,5,1,9,7,1,7,3,7,9,4],[6,1,2,6,5,1,4,7,8],
    [1,2,5,5,2,6,3,0,4,3,4,7],[8,4,7,9,0,5,0,6,5,0,2,6],
    [7,3,9,7,9,4,3,2,9,5,9,6,2,6,9],[3,11,2,7,8,4,10,6,5],
    [5,10,6,4,7,2,4,2,0,2,7,11],[0,1,9,4,7,8,2,3,11,5,10,6],
    [9,2,1,9,11,2,9,4,11,7,11,4,5,10,6],[8,4,7,3,11,5,3,5,1,5,11,6],
    [5,1,11,5,11,6,1,0,11,7,11,4,0,4,11],[0,5,9,0,6,5,0,3,6,11,6,3,8,4,7],
    [6,5,9,6,9,11,4,7,9,7,11,9],
    [10,4,9,6,4,10],[4,10,6,4,9,10,0,8,3],[10,0,1,10,6,0,6,4,0],
    [8,3,1,8,1,6,8,6,4,6,1,10],[1,4,9,1,2,4,2,6,4],
    [3,0,8,1,2,9,2,4,9,2,6,4],[0,2,4,4,2,6],[8,3,2,8,2,4,4,2,6],
    [10,4,9,10,6,4,11,2,3],[0,8,2,2,8,11,4,9,10,4,10,6],
    [3,11,2,0,1,6,0,6,4,6,1,10],[6,4,1,6,1,10,4,8,1,2,1,11,8,11,1],
    [9,6,4,9,3,6,9,1,3,11,6,3],[8,11,1,8,1,0,11,6,1,9,1,4,6,4,1],
    [3,11,6,3,6,0,0,6,4],[6,4,8,11,6,8],
    [7,10,6,7,8,10,8,9,10],[0,7,3,0,10,7,0,9,10,6,7,10],
    [10,6,7,1,10,7,1,7,8,1,8,0],[10,6,7,10,7,1,1,7,3],
    [1,2,6,1,6,8,1,8,9,8,6,7],[2,6,9,2,9,1,6,7,9,0,9,3,7,3,9],
    [7,8,0,7,0,6,6,0,2],[7,3,2,6,7,2],
    [2,3,11,10,6,8,10,8,9,8,6,7],[2,0,7,2,7,11,0,9,7,6,7,10,9,10,7],
    [1,8,0,1,7,8,1,10,7,6,7,10,2,3,11],[11,2,1,11,1,7,10,6,1,6,7,1],
    [8,9,6,8,6,7,9,1,6,11,6,3,1,3,6],[0,9,1,11,6,7],
    [7,8,0,7,0,6,3,11,0,11,6,0],[7,11,6],
    [7,6,11],[3,0,8,11,7,6],[0,1,9,11,7,6],[8,1,9,8,3,1,11,7,6],
    [10,1,2,6,11,7],[1,2,10,3,0,8,6,11,7],[2,9,0,2,10,9,6,11,7],
    [6,11,7,2,10,3,10,8,3,10,9,8],[7,2,3,6,2,7],[7,0,8,7,6,0,6,2,0],
    [2,7,6,2,3,7,0,1,9],[1,6,2,1,8,6,1,9,8,8,7,6],
    [10,7,6,10,1,7,1,3,7],[10,7,6,1,7,10,1,8,7,1,0,8],
    [0,3,7,0,7,10,0,10,9,6,10,7],[7,6,10,7,10,8,8,10,9],
    [6,8,4,11,8,6],[3,6,11,3,0,6,0,4,6],[8,6,11,8,4,6,9,0,1],
    [9,4,6,9,6,3,9,3,1,11,3,6],[6,8,4,6,11,8,2,10,1],
    [1,2,10,3,0,11,0,6,11,0,4,6],[4,11,8,4,6,11,0,2,9,2,10,9],
    [10,9,3,10,3,2,9,4,3,11,3,6,4,6,3],[8,2,3,8,4,2,4,6,2],
    [0,4,2,4,6,2],[1,9,0,2,3,4,2,4,6,4,3,8],[1,9,4,1,4,2,2,4,6],
    [8,1,3,8,6,1,8,4,6,6,10,1],[10,1,0,10,0,6,6,0,4],
    [4,6,3,4,3,8,6,10,3,0,3,9,10,9,3],[10,9,4,6,10,4],
    [4,9,5,7,6,11],[0,8,3,4,9,5,11,7,6],[5,0,1,5,4,0,7,6,11],
    [11,7,6,8,3,4,3,5,4,3,1,5],[9,5,4,10,1,2,7,6,11],
    [6,11,7,1,2,10,0,8,3,4,9,5],[7,6,11,5,4,10,4,2,10,4,0,2],
    [3,4,8,3,5,4,3,2,5,10,5,2,11,7,6],[7,2,3,7,6,2,5,4,9],
    [9,5,4,0,8,6,0,6,2,6,8,7],[3,6,2,3,7,6,1,5,0,5,4,0],
    [6,2,8,6,8,7,2,1,8,4,8,5,1,5,8],[9,5,4,10,1,6,1,7,6,1,3,7],
    [1,6,10,1,7,6,1,0,7,8,7,0,9,5,4],[4,0,10,4,10,5,0,3,10,6,10,7,3,7,10],
    [7,6,10,7,10,8,5,4,10,4,8,10],
    [6,9,5,6,11,9,11,8,9],[3,6,11,0,6,3,0,5,6,0,9,5],
    [0,11,8,0,5,11,0,1,5,5,6,11],[6,11,3,6,3,5,5,3,1],
    [1,2,10,9,5,11,9,11,8,11,5,6],[0,11,3,0,6,11,0,9,6,5,6,9,1,2,10],
    [11,8,5,11,5,6,8,0,5,10,5,2,0,2,5],[6,11,3,6,3,5,2,10,3,10,5,3],
    [5,8,9,5,2,8,5,6,2,3,8,2],[9,5,6,9,6,0,0,6,2],
    [1,5,8,1,8,0,5,6,8,3,8,2,6,2,8],[1,5,6,2,1,6],
    [1,3,6,1,6,10,3,8,6,5,6,9,8,9,6],[10,1,0,10,0,6,9,5,0,5,6,0],
    [0,3,8,5,6,10],[10,5,6],
    [11,5,10,7,5,11],[11,5,10,11,7,5,8,3,0],[5,11,7,5,10,11,1,9,0],
    [10,7,5,10,11,7,9,8,1,8,3,1],[11,1,2,11,7,1,7,5,1],
    [0,8,3,1,2,7,1,7,5,7,2,11],[9,7,5,9,2,7,9,0,2,2,11,7],
    [7,5,2,7,2,11,5,9,2,3,2,8,9,8,2],[2,5,10,2,3,5,3,7,5],
    [8,2,0,8,5,2,8,7,5,10,2,5],[9,0,1,2,3,5,2,5,10,5,3,7],
    [8,2,5,8,5,7,10,2,5,9,5,1,2,1,5],[1,3,5,3,7,5],
    [0,8,7,0,7,1,1,7,5],[9,0,3,9,3,5,5,3,7],[9,8,7,5,9,7],
    [5,8,4,5,10,8,10,11,8],[5,0,4,5,11,0,5,10,11,11,3,0],
    [0,1,9,8,4,10,8,10,11,10,4,5],[10,11,4,10,4,5,11,3,4,9,4,1,3,1,4],
    [2,5,1,2,8,5,2,11,8,4,5,8],[0,4,11,0,11,3,4,5,11,2,11,1,5,1,11],
    [0,2,5,0,5,9,2,11,5,4,5,8,11,8,5],[9,4,5,2,11,3],
    [2,5,10,3,5,2,3,4,5,3,8,4],[5,10,2,5,2,4,4,2,0],
    [3,10,2,3,5,10,3,8,5,4,5,8,0,1,9],[5,10,2,5,2,4,1,9,2,9,4,2],
    [8,4,5,8,5,3,3,5,1],[0,4,5,1,0,5],[8,4,5,8,5,3,9,0,5,0,3,5],[9,4,5],
    [4,11,7,4,9,11,9,10,11],[0,8,3,4,9,7,9,11,7,9,10,11],
    [1,10,11,1,11,4,1,4,0,7,4,11],[3,1,4,3,4,8,1,10,4,7,4,11,10,11,4],
    [4,11,7,9,11,4,9,2,11,9,1,2],[9,7,4,9,11,7,9,1,11,2,11,1,0,8,3],
    [11,7,4,11,4,2,2,4,0],[11,7,4,11,4,2,8,3,4,3,2,4],
    [2,9,10,2,7,9,2,3,7,7,4,9],[9,10,7,9,7,4,10,2,7,8,7,0,2,0,7],
    [3,7,10,3,10,2,7,4,10,1,10,0,4,0,10],[1,10,2,8,7,4],
    [4,9,1,4,1,7,7,1,3],[4,9,1,4,1,7,0,8,1,8,7,1],[4,0,3,7,4,3],[4,8,7],
    [9,10,8,10,11,8],[3,0,9,3,9,11,11,9,10],[0,1,10,0,10,8,8,10,11],
    [3,1,10,11,3,10],[1,2,11,1,11,9,9,11,8],[3,0,9,3,9,11,1,2,9,2,11,9],
    [0,2,11,8,0,11],[3,2,11],[2,3,8,2,8,10,10,8,9],[9,10,2,0,9,2],
    [2,3,8,2,8,10,0,1,8,1,10,8],[1,10,2],[1,3,8,9,1,8],[0,9,1],[0,3,8],[],
]

// MARK: - Marching Cubes Extraction

private func mcExtract(
    vox: [UInt8], mandel: [UInt8],
    NX: Int, NY: Int, NZ: Int,
    toWorld: (Int, Int, Int) -> SIMD3<Float>
) -> [Float] {

    // Corner offsets for each of the 8 cube corners
    let CX = [0,1,1,0,0,1,1,0]
    let CY = [0,0,1,1,0,0,1,1]
    let CZ = [0,0,0,0,1,1,1,1]

    // Edge endpoint corner pairs
    let EA = [0,1,2,3,4,5,6,7,0,1,2,3]
    let EB = [1,2,3,0,5,6,7,4,4,5,6,7]

    var cyanV = [Float]()
    cyanV.reserveCapacity(NX * NY * NZ)

    for ix in 0 ..< NX - 1 {
        for iy in 0 ..< NY - 1 {
            // Gold cells are handled by boxExtract — skip them here.
            guard mandel[ix * NY + iy] == 0 else { continue }
            for iz in 0 ..< NZ - 1 {

                // Build 8-bit configuration index
                var ci = 0
                for k in 0 ..< 8 {
                    if vox[(ix+CX[k])*NY*NZ + (iy+CY[k])*NZ + (iz+CZ[k])] != 0 {
                        ci |= (1 << k)
                    }
                }
                guard ci != 0 && ci != 255 else { continue }
                let edges = Int(MC_EDGE[ci])
                let tris  = MC_TRI[ci]
                guard !tris.isEmpty else { continue }

                // World-space corner positions
                var P = [SIMD3<Float>](repeating: .zero, count: 8)
                for k in 0 ..< 8 {
                    P[k] = toWorld(ix + CX[k], iy + CY[k], iz + CZ[k])
                }

                // Midpoints on active edges (binary field → always exact midpoint)
                var EP = [SIMD3<Float>](repeating: .zero, count: 12)
                for e in 0 ..< 12 where edges & (1 << e) != 0 {
                    EP[e] = (P[EA[e]] + P[EB[e]]) * 0.5
                }

                // Append triangle vertices (all cells here are cyan).
                var i = 0
                while i < tris.count {
                    let a = EP[tris[i]], b = EP[tris[i+1]], c = EP[tris[i+2]]
                    cyanV.append(a.x); cyanV.append(a.y); cyanV.append(a.z)
                    cyanV.append(b.x); cyanV.append(b.y); cyanV.append(b.z)
                    cyanV.append(c.x); cyanV.append(c.y); cyanV.append(c.z)
                    i += 3
                }
            }
        }
    }
    return cyanV
}
