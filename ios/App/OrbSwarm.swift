// The orb as a swarm of 1,500 ice-blue points around the glass core, drawn
// with Metal (Dylan, 2026-12-26: "1500 points. Ice blue. and swarm + orb",
// version C of /mnt/project-files/jarvis-orb/orb-mockup.html). The points
// fill the whole ball and crowd toward a bright middle; faint lines join
// each to its two nearest neighbours. The layout and the lines are worked
// out once; every frame only the turn, the voice and the mood's look are
// sent to the GPU, which places everything (OrbSwarm.metal). One render
// pass also draws the glow, the core and the orbiting dots, so nothing in
// SwiftUI redraws per frame. The Watch keeps the 60-point Canvas drawing.
#if os(iOS) || os(tvOS)
import MetalKit
import SwiftUI
import JarvisKit
import simd

enum OrbSwarm {
    /// How many points make the swarm, on every device.
    static let count = 1500
    /// The glass core's size, as a share of the orb's side (was 0.2 inside
    /// the 60-point shell).
    static let coreShare = 0.13
    /// The lines' opacity: `lineBase + nearness * lineNear`, before the
    /// voice brightens them. Halved from the mockup's 0.05 + 0.26 on his
    /// word (Dylan, 2026-12-26: "we can make the lines connecting the
    /// points a little lighter"); one place to change if he wants more.
    static let lineBase: Float = 0.03
    static let lineNear: Float = 0.13

    /// Ice blue in every mood: the points, and the glow and lines (the
    /// mockup's 205,232,255 and 84,160,240). Moods show through speed, size
    /// and glow instead.
    static let ice = SIMD3<Float>(205, 232, 255) / 255
    static let iceGlow = SIMD3<Float>(84, 160, 240) / 255
    /// The TV's daytime sky: dark slate points and deep blue lines, laid
    /// over rather than added (adding light to a light sky shows nothing).
    static let slate = SIMD3<Float>(0.16, 0.22, 0.30)
    static let slateGlow = SIMD3<Float>(0.10, 0.30, 0.55)

    /// One point as the shader's SwarmPoint: x, y, z and size; then wobble
    /// phase and distance from the middle.
    struct Point {
        var pos: SIMD4<Float>
        var extra: SIMD4<Float>
    }

    /// The swarm he picked (JarvisKit SwarmLayout), ready for the GPU.
    static let points: [Point] = SwarmLayout.points(count: count).map { p in
        Point(pos: SIMD4(Float(p.x), Float(p.y), Float(p.z), Float(p.size)), extra: SIMD4(Float(p.phase), Float(p.depth), 0, 0))
    }

    /// The lines, as pairs of point numbers.
    static let edges: [SIMD2<UInt32>] = SwarmLayout.edges(count: count).map { SIMD2(UInt32($0.0), UInt32($0.1)) }
}

/// The GPU side, set up once for the app: the shaders, and the swarm's
/// points and lines in GPU memory.
final class OrbSwarmRenderer {
    static let shared = OrbSwarmRenderer()

    let device: MTLDevice?
    let queue: MTLCommandQueue?
    private(set) var pointsAdd: MTLRenderPipelineState?
    private(set) var pointsOver: MTLRenderPipelineState?
    private(set) var linesAdd: MTLRenderPipelineState?
    private(set) var linesOver: MTLRenderPipelineState?
    private(set) var discsOver: MTLRenderPipelineState?
    private(set) var discsAdd: MTLRenderPipelineState?
    let pointBuffer: MTLBuffer?
    let edgeBuffer: MTLBuffer?

    private init() {
        // A local first: the buffers' closures can't capture self before
        // every stored property is set.
        let gpu = MTLCreateSystemDefaultDevice()
        device = gpu
        queue = gpu?.makeCommandQueue()
        pointBuffer = OrbSwarm.points.withUnsafeBytes { gpu?.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        edgeBuffer = OrbSwarm.edges.withUnsafeBytes { gpu?.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        guard let device, let library = device.makeDefaultLibrary() else { return }
        pointsAdd = Self.pipeline(device, library, "swarmPointVertex", "swarmPointFragment", additive: true)
        pointsOver = Self.pipeline(device, library, "swarmPointVertex", "swarmPointFragment", additive: false)
        linesAdd = Self.pipeline(device, library, "swarmLineVertex", "swarmLineFragment", additive: true)
        linesOver = Self.pipeline(device, library, "swarmLineVertex", "swarmLineFragment", additive: false)
        discsOver = Self.pipeline(device, library, "discVertex", "discFragment", additive: false)
        discsAdd = Self.pipeline(device, library, "discVertex", "discFragment", additive: true)
    }

    /// One shader pair with premultiplied blending: added on (the swarm's
    /// light, like the mockup's "lighter") or laid over (the core, the dots).
    private static func pipeline(_ device: MTLDevice, _ library: MTLLibrary, _ vertex: String, _ fragment: String, additive: Bool) -> MTLRenderPipelineState? {
        let describe = MTLRenderPipelineDescriptor()
        describe.vertexFunction = library.makeFunction(name: vertex)
        describe.fragmentFunction = library.makeFunction(name: fragment)
        let color = describe.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = additive ? .one : .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = additive ? .one : .oneMinusSourceAlpha
        return try? device.makeRenderPipelineState(descriptor: describe)
    }
}

/// What a frame needs from OrbView, refreshed whenever SwiftUI updates it.
struct OrbSwarmInput {
    var state: OrbView.Mood = .listening
    var level: Double = 0
    var orbit: [OrbitItem] = []
    var opened: String?
    var still = false
    var onLight = false
    var size: CGFloat = 0
    var bleed: CGFloat = 0
    var dotsRiseMs = OrbTuning.dotsDefault
    var coreRiseMs = OrbTuning.coreDefault
}

/// The Metal view under the orb's tap layer. It steps the shared
/// OrbAnimator once per frame on the main thread, so taps and the open
/// label read the same positions it drew.
struct OrbSwarmView: UIViewRepresentable {
    let animator: OrbAnimator
    let input: OrbSwarmInput
    /// Holds still: Reduce Motion, off screen, or the pages sliding.
    let paused: Bool

    func makeCoordinator() -> Drawer { Drawer(animator: animator) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: OrbSwarmRenderer.shared.device)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.isOpaque = false
        view.layer.isOpaque = false
        view.backgroundColor = .clear
        view.framebufferOnly = true
        view.isUserInteractionEnabled = false
        // It breathes slowly: 60 a second looks the same as 120.
        view.preferredFramesPerSecond = 60
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.input = input
        view.isPaused = paused
        view.enableSetNeedsDisplay = paused
        // Held still: draw this one frame (a new dot, Reduce Motion's pose).
        if paused { view.setNeedsDisplay() }
    }

    /// Draws each frame: steps the animator, then one render pass.
    final class Drawer: NSObject, MTKViewDelegate {
        let animator: OrbAnimator
        var input = OrbSwarmInput()

        init(animator: OrbAnimator) {
            self.animator = animator
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            let gpu = OrbSwarmRenderer.shared
            guard input.size > 0, let queue = gpu.queue, let pass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable, let commands = queue.makeCommandBuffer(),
                  let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
            let frame = step()
            encode(frame, in: encoder, view: view)
            encoder.endEncoding()
            commands.present(drawable)
            commands.commit()
        }

        /// Where everything is this frame, in the orb's own points.
        struct Frame {
            var t: Double
            var radius: Double
            var coreRadius: Double
            var side: Double
            var look: OrbLook
        }

        /// Moves the animator on to now and lays out the orb, the way the
        /// Canvas did: the look eases, his voice swells the swarm (up to
        /// ~11%), Jarvis's swells the core, the orbit dots move unless held.
        private func step() -> Frame {
            let t = CACurrentMediaTime()
            let a = animator
            a.held = input.opened != nil
            a.step(to: OrbLook.of(input.state), speaking: input.state == .speaking, level: input.still ? 0 : input.level, dotsRiseMs: input.dotsRiseMs, coreRiseMs: input.coreRiseMs, at: t)
            a.advanceOrbit(input.orbit, at: t, still: input.still || input.opened != nil)
            let look = a.look
            let side = Double(input.size)
            let center = CGPoint(x: side / 2, y: side / 2)
            let breath = 1 + look.breathe * sin(a.breathPhase)
            let radius = side * look.radius * breath * (1 + a.shellVoice * 0.11)
            let coreRadius = side * OrbSwarm.coreShare * look.coreScale * (1 + a.coreVoice * 0.2)
            a.placeOrbit(center: center, radius: Orbit.scale(shellRadius: radius, side: side))
            a.lastCoreRadius = coreRadius
            return Frame(t: t, radius: radius, coreRadius: coreRadius, side: side, look: look)
        }

        /// The pass, back to front: far orbit dots, the glow, the far half
        /// of the swarm, the glass core, the near half, near orbit dots.
        private func encode(_ f: Frame, in encoder: MTLRenderCommandEncoder, view: MTKView) {
            let gpu = OrbSwarmRenderer.shared
            let drawable = view.drawableSize
            let scale = Double(drawable.width) / max(Double(view.bounds.width), 1)
            let bleed = Double(input.bleed)
            let px = { (v: Double) in Float((v + bleed) * scale) }
            let centre = SIMD2<Float>(px(f.side / 2), px(f.side / 2))
            let jarvis = Float(input.still ? 0 : animator.coreVoice)
            let you = Float(animator.shellVoice)
            let light = input.onLight

            // The far orbit dots.
            draw(orbitDiscs(back: true, f, px: px, scale: scale), pipeline: gpu.discsOver, in: encoder, size: drawable)

            // The glow behind the swarm (not on the TV's day sky).
            if !light {
                let b = Float(f.look.coreBright)
                let glowR = Float(f.radius * 1.45 * scale)
                let glowAlpha: Float = min(1, 0.34 + b * 0.5 + jarvis * 0.25)
                let glowSoft: Float = 0.10 + b * 0.2
                let glow = disc(centre, glowR, glowR, OrbSwarm.iceGlow, 1, kind: 0, glowAlpha, glowSoft)
                draw(glow, pipeline: gpu.discsAdd, in: encoder, size: drawable)
            }

            var u = uniforms(f, drawable: drawable, centre: centre, scale: scale, jarvis: jarvis, voice: you + jarvis)
            let points = light ? gpu.pointsOver : gpu.pointsAdd
            let lines = light ? gpu.linesOver : gpu.linesAdd

            // The far half.
            u[5].z = 1
            swarm(u, points: points, lines: lines, in: encoder)

            // The glass core: halo while he talks, the glass, a shine.
            let v = Float(min(1, f.look.coreBright + Double(jarvis)))
            let coreR = Float(f.coreRadius * scale)
            let glowColor = light ? OrbSwarm.slateGlow : OrbSwarm.iceGlow
            var core: [SIMD4<Float>] = []
            if v > 0.01 {
                let grow: Float = 1.15 + v * 0.35
                let halo: Float = coreR * grow
                core += disc(centre, halo, halo, glowColor, v * 0.25, kind: 1, 0.9 / grow, 0)
            }
            core += disc(centre, coreR, coreR, glowColor, 1, kind: 4, v, Float(scale))
            let shineAt: SIMD2<Float> = centre + SIMD2<Float>(-coreR * 0.15, -coreR * 0.52)
            let shineW: Float = coreR * 0.4
            let shineH: Float = coreR * 0.22
            core += disc(shineAt, shineW, shineH, SIMD3<Float>(1, 1, 1), 0.2, kind: 2, 0, 0)
            draw(core, pipeline: gpu.discsOver, in: encoder, size: drawable)

            // The near half.
            u[5].z = 0
            swarm(u, points: points, lines: lines, in: encoder)

            // The near orbit dots.
            draw(orbitDiscs(back: false, f, px: px, scale: scale), pipeline: gpu.discsOver, in: encoder, size: drawable)
        }

        /// The per-frame numbers, in the slots OrbSwarm.metal reads.
        private func uniforms(_ f: Frame, drawable: CGSize, centre: SIMD2<Float>, scale: Double, jarvis: Float, voice: Float) -> [SIMD4<Float>] {
            let m = animator.turn
            let light = input.onLight
            return [
                SIMD4(m.columns.0, 0), SIMD4(m.columns.1, 0), SIMD4(m.columns.2, 0),
                SIMD4(Float(drawable.width), Float(drawable.height), centre.x, centre.y),
                SIMD4(Float(f.radius * scale), Float(f.side * scale), Float(f.t.truncatingRemainder(dividingBy: 10_000)), jarvis),
                SIMD4(voice, input.still ? 0 : 1, 0, Float(scale)),
                SIMD4(light ? OrbSwarm.slate : OrbSwarm.ice, 1),
                SIMD4(light ? OrbSwarm.slateGlow : OrbSwarm.iceGlow, Float(f.look.lineAlpha)),
                SIMD4(OrbSwarm.lineBase, OrbSwarm.lineNear, 0, 0),
            ]
        }

        /// One half of the swarm: its lines, then its points over them.
        private func swarm(_ u: [SIMD4<Float>], points: MTLRenderPipelineState?, lines: MTLRenderPipelineState?, in encoder: MTLRenderCommandEncoder) {
            let gpu = OrbSwarmRenderer.shared
            guard let points, let lines, let pointBuffer = gpu.pointBuffer, let edgeBuffer = gpu.edgeBuffer else { return }
            u.withUnsafeBytes { bytes in
                encoder.setRenderPipelineState(lines)
                encoder.setVertexBuffer(pointBuffer, offset: 0, index: 0)
                encoder.setVertexBytes(bytes.baseAddress!, length: bytes.count, index: 1)
                encoder.setVertexBuffer(edgeBuffer, offset: 0, index: 2)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: OrbSwarm.edges.count)
                encoder.setRenderPipelineState(points)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: OrbSwarm.count)
            }
        }

        /// The orbiting dots on one side, drawn as they were on the Canvas:
        /// a pulsing halo, the dot, and a ring round the one that's open.
        /// Far ones are dimmer, fainter still behind the core.
        private func orbitDiscs(back: Bool, _ f: Frame, px: (Double) -> Float, scale: Double) -> [SIMD4<Float>] {
            let crowd = Orbit.dotScale(count: animator.orbitDots.count)
            let center = f.side / 2
            var out: [SIMD4<Float>] = []
            // Room for 26 dots a side under Metal's 4 KB limit for small data.
            for dot in animator.orbitDots.prefix(26) where (dot.z < 0) == back {
                let near = (dot.z + 1) / 2
                var alpha = dot.alpha * (back ? 0.8 : 1)
                let dx = dot.point.x - center, dy = dot.point.y - center
                if back && (dx * dx + dy * dy).squareRoot() < f.coreRadius { alpha *= 0.6 }
                let isOpen = dot.item.id == input.opened
                let color = OrbView.dotRGB(dot.item.kind, onLight: input.onLight)
                let size = f.side * 0.03 * crowd * (0.7 + near * 0.4) * (0.8 + dot.item.emphasis * 0.3) * (isOpen ? 1.45 : 1)
                let pulse = input.still || input.opened != nil ? 0.5 : 0.5 + 0.5 * sin(f.t * 2.4 + dot.z * 3)
                let halo = Float(size * (2.6 + pulse) / 2 * scale)
                let at = SIMD2(px(dot.point.x), px(dot.point.y))
                out += disc(at, halo, halo, color, Float(0.6 * alpha * dot.item.emphasis), kind: 1, 0, 0)
                let r = Float(size / 2 * scale)
                out += disc(at, r, r, color, Float(alpha * (0.55 + 0.45 * dot.item.emphasis)), kind: 2, 0, 0)
                if isOpen {
                    let ring = Float(size * 2.1 / 2 * scale)
                    out += disc(at, ring, ring, color, 0.8, kind: 3, Float(1.5 * scale), 0)
                }
            }
            return out
        }

        /// One round thing, as the shader's Disc.
        private func disc(_ at: SIMD2<Float>, _ rx: Float, _ ry: Float, _ color: SIMD3<Float>, _ alpha: Float, kind: Float, _ p1: Float, _ p2: Float) -> [SIMD4<Float>] {
            [SIMD4(at.x, at.y, rx, ry), SIMD4(color, alpha), SIMD4(kind, p1, p2, 0)]
        }

        /// Draws a short list of round things.
        private func draw(_ discs: [SIMD4<Float>], pipeline: MTLRenderPipelineState?, in encoder: MTLRenderCommandEncoder, size: CGSize) {
            guard let pipeline, !discs.isEmpty else { return }
            let u = [SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(Float(size.width), Float(size.height), 0, 0)]
            encoder.setRenderPipelineState(pipeline)
            discs.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }
            u.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1) }
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: discs.count / 3)
        }
    }
}
extension OrbView {
    /// A dot's colour as the GPU wants it (OrbView.dotParts).
    static func dotRGB(_ kind: OrbitItem.Kind, onLight: Bool) -> SIMD3<Float> {
        let parts = dotParts(kind, onLight: onLight)
        return SIMD3(Float(parts.r), Float(parts.g), Float(parts.b))
    }
}
#endif
