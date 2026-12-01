// Memory (Dylan, 2026-11-26): what Jarvis remembers, as a web you can
// drag, or a plain list; a tap opens a dot's facts, each with Forget. Since
// 2026-11-30 the web looks and moves like Obsidian's graph view: small
// glowing dots sized by their links, thin lines, a live layout that
// settles, names fading in as you zoom, and a touched dot lighting its
// neighbours while the rest dims. One call for the web, one per dot.
// Dylan 2026-12-01 ("extremely buggy and doesn't scale well", "when
// dragging dots it just glitches"): the layout settles in the background
// before it shows, a frame only draws what's on screen, dots grow with the
// square root of the zoom so they never balloon or vanish, pinching zooms
// about the fingers and never turns into a pan, and the sheet no longer
// slides down while a dot is dragged.
// Dylan 2026-12-01 11:28 AM: "the dot should not expand if i hold it to see
// the edges. And if i drag it, it shouldnt move… make it more responsive and
// fluid on load": holding a dot only lights its links, a drag anywhere pans,
// the last web shows at once on reopening, and a new one opens straight
// away and settles into place on screen, kept fitted until you touch it.
// Dylan 2026-12-01 11:48 AM: "the physics is bad.. it just keeps glitching
// (especially the middle dot)": nothing moves on screen any more. A new web
// is laid out fully in the background (hubs are heavy and Dylan's dot is
// fixed in the middle, so it settles cleanly), fitted once and faded in.
// Dots are sized by how many facts Jarvis holds about them.
import AVFoundation
import SwiftUI
import JarvisKit

struct MemoryView: View {
    @EnvironmentObject private var app: AppModel
    @State private var graph: MemoryGraph?
    @State private var loading = true
    @State private var problem: String?
    @State private var open: OpenNode?
    @State private var query = ""
    @State private var asList = false
    /// The live layout (ForceGraph in JarvisKit), made once the web loads.
    @State private var web: ForceGraph?
    /// Zoom and pan: a web point p shows at middle + pan + p × zoom.
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var pinchStart: CGFloat?
    /// The dot under a finger: it glows, its neighbours light, the rest dims.
    @State private var pressed: Int?
    /// The touch in progress: what it started on, whether it moved, the pan it began from.
    @State private var touch: Touch?
    /// True once the layout has settled, so the frames stop.
    @State private var still = false
    /// The web fades in once it's laid out and fitted.
    @State private var shown = false
    /// The last web and its layout, shown at once when Memory opens again.
    @MainActor private static var cached: (graph: MemoryGraph, web: ForceGraph)?

    /// `pinched`: a second finger zoomed during this touch, so it no longer drags or pans.
    struct Touch { let dot: Int?; let panStart: CGSize; var moved = false; var pinched = false }

    /// The bubble whose sheet is open.
    struct OpenNode: Identifiable { let id: String }

    var body: some View {
        Group {
            if loading {
                ProgressView("Loading memory…")
            } else if let graph, !graph.nodes.isEmpty {
                if asList { list(graph) } else { webView(graph) }
            } else {
                Text(problem ?? "Jarvis hasn't shared his memory web yet.")
                    .foregroundStyle(Theme.frostDim).multilineTextAlignment(.center).padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.sky.ignoresSafeArea())
        .navigationTitle("Memory")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search memory")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Picker("View", selection: $asList) {
                    Image(systemName: "circle.hexagongrid").tag(false).accessibilityLabel("Web")
                    Image(systemName: "list.bullet").tag(true).accessibilityLabel("List")
                }
                .pickerStyle(.segmented)
            }
        }
        .sheet(item: $open) { MemoryNodeSheet(id: $0.id).environmentObject(app) }
        .task { await load() }
    }

    /// Shows the last web at once, then fetches the current one. A changed
    /// web is laid out completely off the main thread, then swapped in.
    private func load() async {
        if let cached = Self.cached {
            graph = cached.graph
            web = cached.web
            loading = false
        }
        do {
            let fresh = try await app.client.memoryGraph()
            if let fresh, fresh != graph {
                let layout = await Task.detached(priority: .userInitiated) {
                    let layout = ForceGraph(fresh)
                    layout.settle()
                    return layout
                }.value
                graph = fresh
                web = layout
                Self.cached = (fresh, layout)
                still = false
            } else if fresh == nil {
                graph = nil
            }
        } catch {
            if graph == nil { problem = error.localizedDescription }
        }
        loading = false
    }

    private func matches(_ node: MemoryGraph.Node) -> Bool {
        query.isEmpty || node.name.localizedCaseInsensitiveContains(query)
    }

    /// The web on one canvas, redrawn each frame while the layout moves
    /// and still once it settles. Drag to pan, pinch to zoom, hold a dot to
    /// light its links, tap a dot for its facts.
    @ViewBuilder
    private func webView(_ graph: MemoryGraph) -> some View {
        if let web {
            GeometryReader { area in
                let middle = CGPoint(x: area.size.width / 2 + pan.width, y: area.size.height / 2 + pan.height)
                TimelineView(.animation(paused: still)) { _ in
                    Canvas { context, _ in
                        web.step()
                        draw(web, graph: graph, in: &context, middle: middle)
                    }
                }
                .contentShape(Rectangle())
                // Panning down mustn't pull the sheet down with it.
                .interactiveDismissDisabled()
                .accessibilityElement()
                .accessibilityLabel("Memory web, \(graph.nodes.count) things. The list shows each one.")
                .gesture(touchGesture(web, middle: middle))
                .simultaneousGesture(pinch(area.size))
                .opacity(shown ? 1 : 0)
                .scaleEffect(shown ? 1 : 0.94)
                .overlay(alignment: .bottomTrailing) { zoomControls(web, area.size) }
                // Each web (the cached one, then a changed one) is already
                // laid out: fit it once and fade it in. Frames stop once nothing
                // is held, since the layout no longer moves.
                .task(id: ObjectIdentifier(web)) {
                    shown = false
                    fit(web, in: area.size, animated: false)
                    withAnimation(.easeOut(duration: 0.35)) { shown = true }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(250))
                        let settled = web.settled && touch == nil
                        if still != settled { still = settled }
                    }
                }
            }
            .background(Color(red: 0.07, green: 0.07, blue: 0.09).ignoresSafeArea())
        }
    }

    /// How big a dot draws: its size grows with the square root of the
    /// zoom, so zoomed out they stay visible and zoomed in they don't balloon.
    private func dotRadius(_ web: ForceGraph, _ i: Int) -> CGFloat {
        max(1.5, web.radius(i) * zoom.squareRoot())
    }

    /// Lines, then dots, then names, Obsidian style. Only what's on screen
    /// (plus a margin) is drawn, and at most 120 names, so a big web stays smooth.
    private func draw(_ web: ForceGraph, graph: MemoryGraph, in context: inout GraphicsContext, middle: CGPoint) {
        let lit = pressed.map { web.neighbours(of: $0).union([$0]) }
        func at(_ i: Int) -> CGPoint { CGPoint(x: middle.x + web.x[i] * zoom, y: middle.y + web.y[i] * zoom) }
        func shows(_ i: Int) -> Bool { (lit?.contains(i) ?? true) && matches(graph.nodes[i]) }
        let screen = CGRect(origin: .zero, size: context.clipBoundingRect.size).insetBy(dx: -40, dy: -40)
        let onScreen = web.ids.indices.filter { screen.contains(at($0)) }
        let visible = Set(onScreen)

        // Thin lines; those touching the pressed dot in its colour.
        for (a, b) in web.edges where visible.contains(a) || visible.contains(b) {
            var path = Path()
            path.move(to: at(a))
            path.addLine(to: at(b))
            if let pressed, a == pressed || b == pressed {
                context.stroke(path, with: .color(Self.color(graph.nodes[pressed].type).opacity(0.8)), lineWidth: 1.2)
            } else {
                context.stroke(path, with: .color(.white.opacity(lit == nil ? 0.13 : 0.04)), lineWidth: 0.7)
            }
        }
        // Dots sized by their links; the others dim while one is pressed.
        for i in onScreen {
            let r = dotRadius(web, i)
            let p = at(i)
            let tint = Self.color(graph.nodes[i].type)
            context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(tint.opacity(shows(i) ? 0.95 : 0.15)))
        }
        // Names fade in as you zoom; big dots and lit ones show sooner.
        // Biggest dots first, and a name that would overlap one already
        // drawn is skipped, so zoomed out the middle never piles up
        // (Dylan 2026-12-01); zooming in spreads them and more appear.
        var taken: [CGRect] = []
        let ordered = onScreen.sorted { a, b in
            let litA = lit?.contains(a) == true, litB = lit?.contains(b) == true
            if litA != litB { return litA }
            return web.degree[a] > web.degree[b]
        }
        for i in ordered {
            guard taken.count < 120 else { break }
            let soon = web.degree[i] >= 6 || lit?.contains(i) == true
            let fade = min(1, max(0, (zoom - (soon ? 0.45 : 0.9)) / 0.4))
            let alpha = shows(i) ? fade : fade * 0.2
            guard alpha > 0.02 else { continue }
            let p = at(i)
            let r = dotRadius(web, i)
            let label = context.resolve(Text(graph.nodes[i].name).font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.85 * alpha)))
            let size = label.measure(in: CGSize(width: 200, height: 30))
            let centre = CGPoint(x: p.x, y: p.y + r + 8)
            let box = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height).insetBy(dx: -3, dy: -1)
            guard !taken.contains(where: { $0.intersects(box) }) else { continue }
            taken.append(box)
            context.draw(label, at: centre)
        }
    }

    /// One gesture for every touch: a dot under the finger lights its links
    /// at once (it doesn't grow); moving pans the web, wherever it started;
    /// a tap on a dot opens it on lift.
    private func touchGesture(_ web: ForceGraph, middle: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if touch == nil {
                    let start = value.startLocation
                    // A 22 pt finger target around any dot, whatever the zoom.
                    let dot = web.nearest(x: (start.x - middle.x) / zoom, y: (start.y - middle.y) / zoom, within: 22 / zoom)
                    touch = Touch(dot: dot, panStart: pan)
                    if let dot {
                        Haptics.play(.tab)
                        withAnimation(.easeOut(duration: 0.15)) { pressed = dot }
                    }
                    still = false
                }
                guard var now = touch, !now.pinched else { return }
                if !now.moved, hypot(value.translation.width, value.translation.height) > 6 {
                    now.moved = true
                    touch = now
                }
                guard now.moved else { return }
                pan = CGSize(width: now.panStart.width + value.translation.width, height: now.panStart.height + value.translation.height)
            }
            .onEnded { _ in
                if let now = touch, let dot = now.dot, !now.moved, !now.pinched { open = OpenNode(id: web.ids[dot]) }
                touch = nil
                withAnimation(.easeOut(duration: 0.3)) { pressed = nil }
            }
    }

    /// Pinch to zoom about the point between the fingers. Once a pinch
    /// starts, the touch stops dragging or panning until every finger lifts,
    /// so letting go of one finger doesn't make the web jump.
    private func pinch(_ size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if pinchStart == nil {
                    pinchStart = zoom
                    touch?.pinched = true
                }
                setZoom((pinchStart ?? zoom) * value.magnification, about: value.startLocation, in: size, animated: false)
            }
            .onEnded { _ in pinchStart = nil }
    }

    /// The zoom limits.
    private static let zoomRange: ClosedRange<CGFloat> = 0.15...4

    /// Zooms about a point on screen (the middle when none is given),
    /// keeping whatever is under it in place.
    private func setZoom(_ value: CGFloat, about point: CGPoint? = nil, in size: CGSize = .zero, animated: Bool = true) {
        let next = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, value))
        let k = next / zoom
        // The point's offset from the screen's middle; zero zooms about the middle.
        var offset = CGSize.zero
        if let point { offset = CGSize(width: point.x - size.width / 2, height: point.y - size.height / 2) }
        let change = {
            pan = CGSize(width: offset.width - (offset.width - pan.width) * k, height: offset.height - (offset.height - pan.height) * k)
            zoom = next
        }
        if animated {
            Haptics.play(.tab)
            withAnimation(.smooth(duration: 0.3), change)
        } else {
            change()
        }
        still = false
    }

    /// Zooms and pans so the whole web fits on screen.
    /// `haptic: false` is the quiet refit while a new web settles: it glides
    /// over the quarter second until the next one.
    private func fit(_ web: ForceGraph, in size: CGSize, animated: Bool = true, haptic: Bool = true) {
        let box = web.bounds
        let wide = max(box.maxX - box.minX, 120) + 80
        let tall = max(box.maxY - box.minY, 120) + 80
        let next = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, min(size.width / wide, (size.height - 120) / tall)))
        let change = {
            zoom = next
            pan = CGSize(width: -(box.minX + box.maxX) / 2 * next, height: -(box.minY + box.maxY) / 2 * next)
        }
        if animated && haptic {
            Haptics.play(.tab)
            withAnimation(.smooth(duration: 0.35), change)
        } else if animated {
            withAnimation(.linear(duration: 0.25), change)
        } else {
            change()
        }
        still = false
    }

    /// − / the zoom (tap: fit the whole web) / +, for when pinching is
    /// awkward (Dylan, 2026-11-27: "allow me to zoom in and out").
    private func zoomControls(_ web: ForceGraph, _ size: CGSize) -> some View {
        HStack(spacing: 0) {
            Button { setZoom(zoom / 1.4) } label: { Image(systemName: "minus").frame(width: 44, height: 44) }
                .disabled(zoom <= Self.zoomRange.lowerBound)
                .accessibilityLabel("Zoom out")
            Button { fit(web, in: size) } label: {
                Text("\(Int((zoom * 100).rounded()))%").font(.footnote.weight(.semibold)).monospacedDigit()
                    .frame(minWidth: 52, minHeight: 44)
            }
            .accessibilityLabel("Fit the whole web")
            Button { setZoom(zoom * 1.4) } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                .disabled(zoom >= Self.zoomRange.upperBound)
                .accessibilityLabel("Zoom in")
        }
        .foregroundStyle(Theme.frost)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(16)
    }

    private func list(_ graph: MemoryGraph) -> some View {
        List(graph.nodes.filter(matches).sorted { $0.name.localizedCompare($1.name) == .orderedAscending }) { node in
            Button { open = OpenNode(id: node.id) } label: {
                HStack {
                    Circle().fill(Self.color(node.type)).frame(width: 10, height: 10)
                    Text(node.name).foregroundStyle(Theme.frost)
                    Spacer()
                    Text("\(node.facts)").foregroundStyle(Theme.frostDim).monospacedDigit()
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    static func color(_ type: String) -> Color {
        switch type {
        case "person": return Theme.glacier
        case "place": return Theme.moss
        case "project": return Theme.ember
        case "routine": return Color(red: 0.78, green: 0.65, blue: 0.94)
        case "preference": return Theme.rose
        case "plan": return Color(red: 0.96, green: 0.84, blue: 0.43)
        case "loop": return Color(red: 1.0, green: 0.56, blue: 0.20)
        default: return Color(white: 0.66)
        }
    }
}

/// One bubble: its facts (swipe to Forget), open loops, and what it links to.
struct MemoryNodeSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var id: String
    @State private var node: MemoryNode?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            List {
                if let node {
                    Section {
                        ForEach(node.facts) { fact in
                            Text(fact.text)
                                .swipeActions {
                                    Button("Forget", role: .destructive) { Task { await forget(fact) } }
                                }
                        }
                    } header: { Text("\(node.type.capitalized) · \(node.facts.count) facts") }
                    if !node.loops.isEmpty {
                        Section("Open loops") {
                            ForEach(node.loops, id: \.text) { loop in Text(loop.text) }
                        }
                    }
                    if !node.links.isEmpty {
                        Section("Linked") {
                            ForEach(node.links) { other in
                                Button { id = other.id } label: {
                                    HStack {
                                        Text(other.name).foregroundStyle(Theme.frost)
                                        Spacer()
                                        if let kind = other.kind { Text(kind).foregroundStyle(Theme.frostDim) }
                                    }
                                }
                            }
                        }
                    }
                } else if let problem {
                    Text(problem).foregroundStyle(Theme.rose)
                } else {
                    ProgressView("Loading…")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.sky.ignoresSafeArea())
            .navigationTitle(node?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SheetClose { dismiss() } }
            .task(id: id) { await load() }
        }
        .presentationDetents([.medium, .large])
    }

    private func load() async {
        node = nil
        problem = nil
        do { node = try await app.client.memoryNode(id) } catch { problem = error.localizedDescription }
    }

    private func forget(_ fact: MemoryNode.Fact) async {
        do {
            try await app.client.forgetFact(fact.id)
            Haptics.play(.runOK)
            await load()
        } catch {
            problem = error.localizedDescription
            Haptics.play(.runFailed)
        }
    }
}

/// Settings' Voice section: pick Kokoro's voice and speed, hear it, save.
struct VoiceSection: View {
    @EnvironmentObject private var app: AppModel
    @State private var settings: VoiceSettings?
    @State private var saved: VoiceSettings?
    @State private var busy: String?
    @State private var problem: String?
    @State private var player: AVAudioPlayerBox?

    var body: some View {
        Section {
            if let binding = Binding($settings) {
                Picker("Voice", selection: binding.voice) {
                    ForEach(binding.wrappedValue.voices) { option in
                        Text("\(option.name) (\(option.kind))").tag(option.id)
                    }
                }
                VStack(alignment: .leading) {
                    Text("Speed \(binding.wrappedValue.speed, specifier: "%.2f")×")
                    Slider(value: binding.speed, in: 0.7...1.4, step: 0.05)
                }
                HStack {
                    Button("Play") { Task { await play() } }.buttonStyle(.borderless)
                    Spacer()
                    if let busy {
                        ProgressView().accessibilityLabel(busy)
                    } else {
                        Button("Save") { Task { await save() } }
                            .buttonStyle(.borderless)
                            .disabled(settings == saved)
                    }
                }
            } else if let problem {
                Text(problem).foregroundStyle(Theme.rose)
            } else {
                ProgressView("Loading voice…")
            }
            if settings != nil, let problem { Text(problem).font(.footnote).foregroundStyle(Theme.rose) }
        } header: {
            Text("Voice")
        } footer: {
            Text("How Jarvis sounds when he talks back. Saved on the PC; he uses it from his next reply.")
        }
        .task {
            do {
                settings = try await app.client.voiceSettings()
                saved = settings
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func play() async {
        guard let settings else { return }
        busy = "Getting a sample"
        problem = nil
        do {
            player = try AVAudioPlayerBox(data: try await app.client.voiceSample(settings))
        } catch {
            problem = error.localizedDescription
        }
        busy = nil
    }

    private func save() async {
        guard let settings else { return }
        busy = "Saving"
        problem = nil
        do {
            try await app.client.saveVoice(settings)
            saved = settings
            Haptics.play(.runOK)
        } catch {
            problem = error.localizedDescription
            Haptics.play(.runFailed)
        }
        busy = nil
    }
}

/// Holds the sample's player so it keeps playing after the call returns.
final class AVAudioPlayerBox {
    private let player: AVAudioPlayer
    init(data: Data) throws {
        player = try AVAudioPlayer(data: data)
        player.play()
    }
}
