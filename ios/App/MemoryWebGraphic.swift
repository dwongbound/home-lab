// Jarvis's memory web as a picture for the Apple TV carousel and the iPad
// kiosk (Dylan, 2026-12-01: "add memory graph to the apple tv as part of
// the carousel and the ipad kiosk. its a cool graphic"). The same layout as
// the Memory screen, settled in the background and fitted to the box, with
// no names: these screens are on show to anyone in the room. Nothing to
// touch, and nothing moves once drawn, so it costs no frames.
import SwiftUI
import JarvisKit

struct MemoryWebGraphic: View {
    let graph: MemoryGraph
    /// The lines' and caption's colour: white on the kiosk's dark glass, the
    /// lamp palette's ink on the TV (its cards can be light).
    var ink: Color = .white
    /// The settled layout, made off the main thread when the graph arrives.
    @State private var web: ForceGraph?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Canvas { context, size in
                guard let web else { return }
                draw(web, in: &context, size: size)
            }
            .opacity(web == nil ? 0 : 1)
            .animation(.easeOut(duration: 0.8), value: web == nil)
            Text(caption).font(.callout).foregroundStyle(ink.opacity(0.66))
        }
        .task(id: graph) {
            let graph = graph
            web = await Task.detached(priority: .utility) {
                let layout = ForceGraph(graph)
                layout.settle()
                return layout
            }.value
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Jarvis's memory web")
        .accessibilityValue(caption)
    }

    /// "312 things · 540 links".
    private var caption: String {
        "\(graph.nodes.count) things · \(graph.links.count) links"
    }

    /// Lines, then dots, fitted to the box with a margin. Big dots (many
    /// links) get a soft glow so the hubs stand out.
    private func draw(_ web: ForceGraph, in context: inout GraphicsContext, size: CGSize) {
        let box = web.bounds
        let wide = CGFloat(max(box.maxX - box.minX, 1))
        let tall = CGFloat(max(box.maxY - box.minY, 1))
        let scale = min((size.width - 24) / wide, (size.height - 24) / tall)
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        let centre = CGPoint(x: (box.minX + box.maxX) / 2, y: (box.minY + box.maxY) / 2)
        func at(_ i: Int) -> CGPoint {
            CGPoint(x: middle.x + (web.x[i] - centre.x) * scale, y: middle.y + (web.y[i] - centre.y) * scale)
        }
        // Dots grow with the square root of the scale, as on the Memory screen.
        let dotScale = max(0.5, min(2, scale.squareRoot()))

        var lines = Path()
        for (a, b) in web.edges {
            lines.move(to: at(a))
            lines.addLine(to: at(b))
        }
        context.stroke(lines, with: .color(ink.opacity(0.16)), lineWidth: 0.8)

        // The eight dots Jarvis knows most about glow, as their size says.
        let hubs = web.facts.sorted(by: >).prefix(8).last ?? Int.max
        for i in web.ids.indices {
            let r = max(1.5, web.radius(i) * dotScale)
            let p = at(i)
            let tint = Self.color(graph.nodes[i].type)
            if web.facts[i] >= hubs && web.facts[i] > 2 {
                var glow = context
                glow.addFilter(.blur(radius: r * 1.2))
                glow.fill(Path(ellipseIn: CGRect(x: p.x - r * 2.2, y: p.y - r * 2.2, width: r * 4.4, height: r * 4.4)), with: .color(tint.opacity(0.4)))
            }
            context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(tint.opacity(0.95)))
        }
    }

    /// A dot's colour by what it is. Kept in step with MemoryView.color on
    /// the Memory screen (a copy: the TV app doesn't build MemoryView).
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
