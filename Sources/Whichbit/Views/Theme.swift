import SwiftUI

extension Color {
    init(_ rgb: Int) {
        self.init(red:Double(rgb >> 16 & 255)/255,green:Double(rgb >> 8 & 255)/255,blue:Double(rgb & 255)/255)
    }
    static func pair(_ day: Int,_ night: Int) -> Color {
        Color(nsColor:NSColor(name:nil) { appearance in
            NSColor(Color(appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? night : day))
        })
    }
    static let navigation = pair(0x363638,0xcccccc)
    static let watermark = pair(0xacadaf,0x585858)
    static let paper = pair(0xffffff,0x111111)
    static let panel = pair(0xf2f2f3,0x171717)
    static let ink = pair(0x1e2024,0xf5f5f5)
    static let muted = pair(0x565b62,0xb4b4b4)
    static let faint = pair(0x666c74,0x969696)
    static let edge = pair(0xdfe1e5,0x303030)
    static let citation = pair(0x466782,0x9eb4c6)
    static let question = pair(0xeff1f4,0x1e1e1e)
    static let wash = pair(0xedeff2,0x252525)
    static let soft = pair(0xf6f7f9,0x191919)
    static let composer = pair(0xffffff,0x2f2f2f)
    static let surface = pair(0xffffff,0x242424)
    static let segment = pair(0xffffff,0x484848)
    static let activeRow = pair(0xdcdfe4,0x303030)
    static let seam = pair(0xd6d9df,0x2b2b2b)
    static let fieldHint = pair(0x686e77,0xa2a2a2)
    static let fieldLine = pair(0xd6d9de,0x3b3b3b)
    static let emphasis = pair(0x313740,0xe5e6ea)
    static let track = pair(0xe5e7eb,0x343436)
    static let danger = pair(0xc4362c,0xff897e)
    static let good = pair(0x18764c,0x6ed9a3)
    static let create = pair(0x1168bf,0x4da6ff)
    static let idleSend = pair(0xa7aeb6,0xababab)
}
extension Font {
    // AppKit rounds intermediate NSFont.Weight values to regular. Use the
    // OpenType weight axis to keep labels a little lighter at desktop sizes.
    static func workspace(_ size: CGFloat) -> Font {
        let system = NSFont.systemFont(ofSize:size)
        let descriptor = system.fontDescriptor.addingAttributes([.variation:[0x77676874:355]]) // wght
        return Font(NSFont(descriptor:descriptor,size:size) ?? system)
    }
    static let ui = Font.system(size:14)
    static let small = Font.system(size:13)
    static let captionUI = Font.system(size:12,weight:.medium)
    static let sectionLabel = Font.system(size:13,weight:.medium)
    static let control = Font.system(size:13,weight:.medium)
    static let heading = Font.system(size:14,weight:.semibold)
    static let reading = Font.system(size:14.5)
    static let pageTitle = Font.system(size:24,weight:.semibold)
    static let itemTitle = Font.system(size:20,weight:.semibold)
}
extension View {
    func box(_ color: Color = .paper, radius: CGFloat = 10, focused: Bool = false) -> some View {
        background(color,in:.rect(cornerRadius:radius))
            .overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(focused ? Color.accentColor : Color.edge,lineWidth:focused ? 2 : 1).allowsHitTesting(false))
    }
    func elevated(radius: CGFloat = 15) -> some View {
        background {
            RoundedRectangle(cornerRadius:radius).fill(Color.surface)
                .shadow(color:.black.opacity(0.115),radius:15,y:6)
                .shadow(color:.black.opacity(0.065),radius:3,y:1)
        }.overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(Color.ink.opacity(0.115)).allowsHitTesting(false))
    }
    // AppKit dims native placeholders even when the prompt specifies a color.
    func fieldHint(_ text: String, empty: Bool) -> some View {
        overlay(alignment:.leading) {
            if empty {
                Text(text).foregroundStyle(Color.fieldHint).lineLimit(1)
                    .padding(.leading,2).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
    func pageHeading() -> some View {
        font(.pageTitle).tracking(-0.55).foregroundStyle(Color.ink)
    }
    func muted() -> some View { font(.small).foregroundStyle(Color.muted) }
    func selectedRow(_ selected: Bool) -> some View {
        background(selected ? Color.activeRow : .clear,in:.rect(cornerRadius:8))
    }
}

struct Rule: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(vertical ? Color.seam : Color.edge).frame(width:vertical ? 1:nil,height:vertical ? nil:1)
    }
}
struct HoverStyle: ButtonStyle {
    var tint: Color = .ink
    var corner: CGFloat = 8
    func makeBody(configuration: Configuration) -> some View {
        Face(label:configuration.label,pressed:configuration.isPressed,tint:tint,corner:corner)
    }
    struct Face: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        let tint: Color
        let corner: CGFloat
        @Environment(\.isEnabled) var enabled
        @Environment(\.accessibilityReduceMotion) var reduced
        @Environment(\.colorSchemeContrast) var contrast
        @Environment(\.isFocused) var focused
        @State var over = false
        var body: some View {
            label.contentShape(Rectangle())
                .overlay {
                    RoundedRectangle(cornerRadius:corner)
                        .fill(tint.opacity(!enabled ? 0 : pressed ? 0.115 : over ? 0.055 : 0))
                        .allowsHitTesting(false)
                }
                .overlay {
                    if focused {
                        RoundedRectangle(cornerRadius:corner).strokeBorder(Color.accentColor,lineWidth:2)
                            .allowsHitTesting(false)
                    }
                }
                .opacity(enabled ? 1 : contrast == .increased ? 0.68 : 0.48)
                .animation(reduced ? nil:.easeOut(duration:0.10),value:over)
                .onHover { over = $0 }
        }
    }
}

struct IconButton: View {
    let symbol: String
    let title: String
    let action: () -> Void
    let tint: Color
    init(_ symbol: String,_ title: String, tint: Color = .muted, action: @escaping () -> Void) {
        self.symbol = symbol; self.title = title; self.tint = tint; self.action = action
    }
    var body: some View {
        Button(action:action) {
            Group {
                if symbol == "ellipsis" {
                    HStack(spacing:3) {
                        ForEach(0..<3,id:\.self) { _ in Circle().frame(width:2.5,height:2.5) }
                    }
                } else if symbol == "sidebar.left" || symbol == "sidebar.right" {
                    RoundedRectangle(cornerRadius:2.5,style:.continuous)
                        .strokeBorder(lineWidth:1.15)
                        .frame(width:14.5,height:12)
                        .overlay {
                            Rectangle().frame(width:1.1,height:11)
                                .offset(x:symbol == "sidebar.left" ? -2.6:2.6)
                        }
                } else {
                    Image(systemName:symbol).font(.system(size:14))
                }
            }.foregroundStyle(tint).frame(width:28,height:28)
        }.buttonStyle(HoverStyle()).help(title).accessibilityLabel(title)
    }
}

struct Action: View {
    enum Kind { case primary, secondary, quiet, destructive }
    let title: String
    var symbol: String?
    var kind: Kind
    var perform: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String,_ symbol: String? = nil,_ kind: Kind = .secondary, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.kind = kind; perform = action
    }
    var body: some View {
        Button(action:perform) {
            HStack(spacing:6) {
                if let symbol {
                    Image(systemName:symbol).renderingMode(.template).font(.system(size:12,weight:.medium))
                }
                Text(title).lineLimit(1)
            }.font(.control).fixedSize()
                .foregroundStyle(kind == .primary ? Color.paper : kind == .destructive ? .white : kind == .quiet ? .muted : .ink)
                .padding(.horizontal,12).frame(height:30)
                .background(kind == .primary ? Color.ink : kind == .destructive ? .danger : .clear,in:Capsule())
                .overlay(RoundedRectangle(cornerRadius:15,style:.circular).strokeBorder(kind == .secondary ? Color.muted.opacity(0.26):.clear))
        }.buttonStyle(HoverStyle(tint:kind == .primary ? .paper:.ink,corner:16))
    }
}

struct Entry: View {
    var prompt: String
    @Binding var text: String
    var icon: String?
    var autofocus = false
    var submit: () -> Void = {}
    @FocusState private var focus: Bool
    var body: some View {
        HStack(spacing:8) {
            if let icon { Image(systemName:icon).foregroundStyle(Color.muted) }
            TextField(prompt,text:$text,prompt:Text("")).textFieldStyle(.plain).focused($focus)
                .fieldHint(prompt,empty:text.isEmpty).accessibilityLabel(prompt).onSubmit(submit)
            Button { text = ""; focus = true } label: {
                    Image(systemName:"xmark.circle.fill").foregroundStyle(Color.faint).frame(width:22,height:24)
            }.buttonStyle(HoverStyle(corner:6)).accessibilityLabel("Clear " + prompt)
                .opacity(text.isEmpty ? 0:1).disabled(text.isEmpty).accessibilityHidden(text.isEmpty)
        }.font(.ui).padding(.horizontal,11).frame(height:36)
            .box(.paper,radius:9,focused:focus).task { if autofocus { await Task.yield(); focus = true } }
    }
}
struct WritingArea: View {
    @AppStorage("readingSize") private var readingSize = "Default"
    @Binding var text: String
    let prompt: String
    var plain = false
    var autofocus = false
    @FocusState var focus: Bool
    var body: some View {
        ZStack(alignment:.topLeading) {
            TextEditor(text:$text).accessibilityLabel(prompt).scrollContentBackground(.hidden).focused($focus)
                .padding(.vertical,10).padding(.horizontal,7)
            if text.isEmpty { Text(prompt).foregroundStyle(Color.faint).padding(.horizontal,12).padding(.vertical,10).allowsHitTesting(false).accessibilityHidden(true) }
        }.font(plain ? .reading(readingSize):.ui).lineSpacing(4)
            .box(plain ? .paper:.soft,focused:focus)
            .task { if autofocus { await Task.yield(); focus = true } }
    }
}
struct ChoiceBar: View {
    @Namespace private var track
    @Environment(\.accessibilityReduceMotion) private var reduced
    let options: [String]
    @Binding var selected: String
    var body: some View {
        HStack(spacing:2) {
            ForEach(options,id:\.self) { option in
                Button { selected = option } label: {
                    Text(option).font(.captionUI).lineLimit(1).minimumScaleFactor(0.9).foregroundStyle(option == selected ? Color.ink:.muted)
                        .frame(maxWidth:.infinity).frame(height:27)
                        .background {
                            if selected == option {
                                RoundedRectangle(cornerRadius:7).fill(Color.segment)
                                    .shadow(color:.black.opacity(0.09),radius:2,y:1)
                                    .matchedGeometryEffect(id:"selection",in:track)
                            }
                        }
                }.buttonStyle(HoverStyle()).accessibilityAddTraits(option == selected ? .isSelected : [])
            }
        }.padding(3).background(Color.track,in:.rect(cornerRadius:10))
            .animation(reduced ? nil:.easeInOut(duration:0.16),value:selected)
    }
}
struct EmptyLabel: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing:9) {
            Image(systemName:icon).font(.system(size:23,weight:.light)).foregroundStyle(Color.muted).padding(.bottom,3)
            Text(title).font(.heading)
            Text(detail).muted().lineSpacing(3).multilineTextAlignment(.center).frame(maxWidth:310)
        }.frame(maxWidth:.infinity).padding(.vertical,28)
    }
}
struct SideRow: View {
    var symbol: String
    var name: String
    var key = ""
    var selected = false
    var action: () -> Void
    var body: some View {
        Button(action:action) {
            HStack(spacing:8) {
                Image(systemName:symbol).font(.system(size:14)).frame(width:19).foregroundStyle(Color.ink.opacity(0.82))
                Text(name).font(selected ? .workspace(15).weight(.medium):.workspace(15)).lineLimit(1)
                Spacer(minLength:0)
                if !key.isEmpty { Text(key).foregroundStyle(Color.faint).font(.system(size:12)).lineLimit(1).monospacedDigit() }
            }.padding(.leading,8).padding(.trailing,10).frame(height:34).selectedRow(selected)
        }.buttonStyle(HoverStyle()).accessibilityAddTraits(selected ? .isSelected:[])
    }
}
extension Font {
    private static let smallReading = workspace(13)
    private static let defaultReading = workspace(15)
    private static let largeReading = workspace(17)

    static func reading(_ size: String) -> Font {
        size == "Small" ? smallReading : size == "Large" ? largeReading : defaultReading
    }
}

// The accessory owns the same space at rest, on hover and under keyboard focus.
struct RowAccessory: View {
    let pinned: Bool
    let visible: Bool
    let symbol: String
    let title: String
    let action: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        let reveal = (visible && enabled) || focused
        ZStack {
            if pinned {
                Image(systemName:"pin.fill").font(.system(size:11)).foregroundStyle(Color.faint)
                    .opacity(reveal ? 0:1).accessibilityHidden(true)
            }
            IconButton(symbol,title,action:action)
                .focused($focused).opacity(reveal ? 1:0.001)
                .allowsHitTesting(reveal)
        }.frame(width:28,height:28)
            .animation(reduced ? nil:.easeOut(duration:0.10),value:reveal)
    }
}

struct RowPressStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
            .opacity(!enabled ? 0.55 : configuration.isPressed ? 0.65:1)
    }
}

extension View {
    func navigationRow(selected: Bool,hovered: Bool) -> some View {
        modifier(NavigationRowStyle(selected:selected,hovered:hovered))
    }
}

private struct NavigationRowStyle: ViewModifier {
    let selected: Bool
    let hovered: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius:10)
                .fill(selected ? Color.ink.opacity(0.10) : hovered && enabled ? Color.ink.opacity(0.055):.clear)
                .animation(reduced ? nil:.easeOut(duration:0.10),value:hovered)
        }.contentShape(Rectangle())
    }
}

struct CopyButton: View {
    let desk: Desk
    let title: String
    let text: () -> String
    @State private var confirmation = 0
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let copied = confirmation != 0
        IconButton(copied ? "checkmark":"doc.on.doc",copied ? "Copied":title,tint:copied ? .good:.muted) {
            guard desk.copy(text(),inline:true) else { confirmation = 0; return }
            confirmation += 1
            AccessibilityNotification.Announcement("Copied").post()
        }
        .contentTransition(reduced ? .identity:.symbolEffect(.replace))
        .animation(reduced ? nil:.easeOut(duration:0.14),value:copied)
        .task(id:confirmation) {
            guard copied else { return }
            do { try await Task.sleep(for:.milliseconds(1350)) } catch { return }
            confirmation = 0
        }
    }
}
