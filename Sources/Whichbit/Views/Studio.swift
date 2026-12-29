import SwiftUI
import AVFoundation

extension Format {
    var subtitle: String {
        switch self {
        case .audio: "Listen to a two-voice conversation."
        case .map: "Explore connections between ideas."
        case .brief: "Review key findings and limitations."
        case .cards: "Practice recall one card at a time."
        case .quiz: "Test your knowledge with multiple choice."
        case .slides: "Build a presentation you can export as PDF."
        case .guide: "Pull together concepts and review prompts."
        case .table: "Compare details in structured rows."
        case .faq: "Answer common questions."
        case .timeline: "Trace events in chronological order."
        case .custom: "Choose the audience, focus, and structure."
        case .note: "Write a note."
        }
    }
}
struct Studio: View {
    @Bindable var desk: Desk
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text("Studio").font(.heading)
                Spacer()
                IconButton("xmark","Close Studio") { desk.dismissDrawer() }
            }.padding(.leading,20).padding(.trailing,10).frame(height:WindowMetrics.header).background(WindowDragGestureView())
            ChoiceBar(options:["Create","Saved"],selected:Binding(get:{ desk.studioNotes ? "Saved":"Create" },set:{ desk.studioNotes = $0 == "Saved" }))
                .padding(.horizontal,15).padding(.vertical,5)
            if desk.studioNotes && (desk.book.outputs.count > 6 || !desk.savedFilter.isEmpty) {
                Entry(prompt:"Find saved work",text:$desk.savedFilter,icon:"magnifyingglass").padding(.horizontal,15).padding(.vertical,4)
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:2) {
                    if desk.studioNotes {
                        SideRow(symbol:"plus",name:"New note") { desk.show(.note(nil)) }
                        if desk.book.outputs.isEmpty { EmptyLabel(icon:"bookmark",title:"No saved work",detail:"Save an answer or create something from your sources.") }
                        let saved = desk.book.outputs.filter { desk.savedFilter.trimmed.isEmpty || $0.title.localizedCaseInsensitiveContains(desk.savedFilter.trimmed) || $0.format.rawValue.localizedCaseInsensitiveContains(desk.savedFilter.trimmed) }
                        if saved.isEmpty && !desk.book.outputs.isEmpty { Text("No matching items").muted().padding(10) }
                        ForEach(saved) { output in
                            Button { desk.show(.output(output.id)) } label: {
                                HStack(spacing:10) {
                                    Image(systemName:output.format.symbol).foregroundStyle(Color.muted).frame(width:20)
                                    VStack(alignment:.leading,spacing:5) {
                                        Text(output.title).font(.ui.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                                        Text(output.format.rawValue + " · " + (output.model == "Example" ? "Example" : output.date.formatted(.dateTime.month().day()))).muted()
                                    }
                                    Spacer(minLength:0)
                                }.padding(10)
                            }.buttonStyle(HoverStyle())
                        }
                    } else {
                        ForEach(Format.allCases.dropLast()) { format in
                            if let heading = group(format) {
                                Text(heading).font(.sectionLabel).foregroundStyle(Color.muted).padding(.leading,10).frame(height:28).padding(.top,8)
                            }
                            SideRow(symbol:format.symbol,name:format.rawValue) { desk.show(.generate(format)) }.help(format.subtitle)
                        }
                    }
                }.padding(.horizontal,10).padding(.bottom,12)
            }.id(desk.studioNotes)
        }
    }
    func group(_ format: Format) -> String? {
        switch format {
        case .audio: "Overviews"
        case .cards: "Study and present"
        case .table: "Analyze"
        default: nil
        }
    }
}

struct GenerationPanel: View {
    let desk: Desk
    let format: Format
    private var limit: Int {
        get { desk.creationLimits[key] ?? 6 }
        nonmutating set { desk.creationLimits[key] = newValue }
    }
    var key: String { desk.book.id.uuidString + format.rawValue }
    var prompt: String { desk.drafts[key] ?? "" }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:10) {
                Image(systemName:format.symbol).font(.system(size:17)).foregroundStyle(Color.muted)
                Text(format.rawValue).font(.itemTitle)
            }
            Text(format.subtitle).foregroundStyle(Color.muted).lineSpacing(3)
            VStack(alignment:.leading,spacing:9) {
                Text("Instructions").font(.ui.weight(.medium))
                WritingArea(text:Binding(get:{ prompt },set:{ desk.drafts[key] = $0 }),prompt:"Add a topic, audience, or language…").frame(minHeight:80,maxHeight:158)
                if prompt.count > 1500 { Text("\(prompt.count) / 1,800").font(.small).foregroundStyle(prompt.count > 1800 ? Color.danger:.muted) }
            }
            OptionGroup {
                SettingRow(title:"Maximum items") {
                    HStack(spacing:6) {
                        IconButton("minus","Fewer items") { limit -= 1 }.disabled(limit <= 3)
                        Text("\(limit)").monospacedDigit().frame(width:22)
                        IconButton("plus","More items") { limit += 1 }.disabled(limit >= 10)
                    }
                }
                SettingRow(title:desk.studioSelection == nil ? "Notebook sources" : "This creation") {
                    Button { desk.openFly(.studioScope) } label: {
                        HStack { Text("\(desk.studioSources.count) selected"); Image(systemName:"chevron.down").font(.caption) }.muted().padding(5)
                    }.buttonStyle(HoverStyle()).trigger(.studioScope)
                }
            }
            Spacer(minLength:0)
            if desk.showingJob && desk.activeFormat == format {
                Label("You can keep working while this saves to Studio.",systemImage:"info.circle").muted()
            } else {
                HStack {
                    Button { desk.settings(.models) } label: {
                        Label(desk.engine.ready ? desk.engine.displayName:"Set up model",systemImage:"cpu")
                    }.buttonStyle(HoverStyle()).muted()
                    Spacer()
                    Action(desk.studioSources.isEmpty ? (desk.book.sources.isEmpty ? "Add sources":"Select sources") : "Generate",nil,.primary) {
                        if desk.studioSources.isEmpty { desk.fly = desk.book.sources.isEmpty ? .add:.studioScope }
                        else { desk.generate(format,focus:prompt,limit:limit,selection:desk.studioSources) }
                    }.disabled(prompt.count > 1800 || desk.busy)
                }
            }
        }.padding(.horizontal,20).padding(.top,10).padding(.bottom,18)
    }
}

@Observable @MainActor final class Narrator: NSObject, AVSpeechSynthesizerDelegate {
    let synth = AVSpeechSynthesizer()
    var playing = false
    var paused = false
    var rate = 0.47
    var cursor = 0
    private var positions = [ObjectIdentifier:Int]()
    override init() { super.init(); synth.delegate = self }
    func start(_ output: Output) {
        if playing {
            if paused { synth.continueSpeaking() } else { synth.pauseSpeaking(at:.word) }
            paused.toggle()
            return
        }
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" && $0.voiceTraits.isEmpty }
        for (offset,item) in output.items.enumerated() {
            for (i,s) in [item.heading,item.detail].enumerated() {
                let position = offset * 2 + i
                guard position >= cursor else { continue }
                let speech = AVSpeechUtterance(string:s)
                positions[ObjectIdentifier(speech)] = position
                speech.rate = Float(rate)
                speech.postUtteranceDelay = 0.3
                if !voices.isEmpty { speech.voice = voices[i % voices.count] }
                synth.speak(speech)
            }
        }
        playing = true
    }
    func stop() { positions.removeAll(); synth.stopSpeaking(at:.immediate); paused = false; playing = false }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            if let position = positions[id] { cursor = position }
        }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard positions.removeValue(forKey:id) != nil else { return }
            if positions.isEmpty { playing = false; paused = false; cursor = 0 }
        }
    }
}

struct Viewer: View {
    let desk: Desk
    let output: Output
    @AppStorage("readingSize") private var size = "Default"
    @State private var index = 0
    @State private var flipped = false
    @State private var answers = [Int:String]()
    @State private var expandedQuestions: Set<Int> = [0]
    @State private var narrator = Narrator()
    private var ref: Int? {
        get { desk.outputPassage }
        nonmutating set { desk.outputPassage = newValue }
    }
    @State private var editing = false
    private var progress: StudyProgress {
        StudyProgress(index:index,answers:answers,flipped:flipped,speech:narrator.cursor,rate:narrator.rate)
    }
    var item: Item { output.items[index] }
    var isNote: Bool { output.format == .note }
    var score: Int { answers.filter { output.items[$0.key].detail == $0.value }.count }
    var draft: String { desk.drafts[desk.book.id.uuidString + output.id.uuidString] ?? output.body }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            if let ref {
                PassageView(desk:desk,refs:output.evidence,initial:ref)
            } else {
                VStack(alignment:.leading,spacing:9) {
                    EditableTitle(desk:desk,title:output.title) { title in
                        if let i = desk.book.outputs.firstIndex(where:{ $0.id == output.id }) {
                            desk.book.outputs[i].title = title; desk.save()
                        }
                    }
                    HStack(spacing:6) {
                        Text(output.format.rawValue).fixedSize()
                        if !output.model.isEmpty {
                            Text("·")
                            Text(ModelChoice.title(for:output.model)).lineLimit(1).truncationMode(.middle)
                        }
                        Text("·")
                        Text(output.date.formatted(date:.abbreviated,time:.omitted)).fixedSize()
                        if !output.prompt.isEmpty { Text("·"); Text(output.prompt).lineLimit(1).help(output.prompt) }
                    }.muted().lineLimit(1)
                    if let count = output.selectedCount {
                        let refs = isNote ? References.numbers(output.body,count:output.evidence.count) : output.items.map(\.citation)
                        let cited = Set(refs.filter { $0 > 0 && $0 <= output.evidence.count }.map { output.evidence[$0-1].source })
                        Text(output.evidence.coverage(of:count) + " · \(cited.count) cited").muted()
                    }
                }.padding(.horizontal,20).padding(.top,10).padding(.bottom,18)
                if output.format == .audio { player.padding(.horizontal,20).padding(.bottom,15) }
                if isNote && editing {
                    WritingArea(text:Binding(get:{ draft },set:{ desk.drafts[desk.book.id.uuidString + output.id.uuidString] = $0 }),prompt:"Write a note…",plain:true,autofocus:true).padding(.horizontal,18)
                } else if [.slides,.cards,.quiz].contains(output.format) { study }
                else { document }
                footer
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .onAppear {
                editing = isNote && desk.drafts[desk.book.id.uuidString + output.id.uuidString] != nil
                if let saved = desk.journal.state.study?[desk.book.id]?[output.id]?.restored(for:output) {
                    index = saved.index
                    answers = saved.answers
                    flipped = saved.flipped
                    narrator.cursor = saved.speech
                    narrator.rate = saved.rate
                }
            }
            .onChange(of:progress) { _,value in
                guard desk.book.outputs.contains(where:{ $0.id == output.id }) else { return }
                if desk.journal.state.study == nil { desk.journal.state.study = [:] }
                desk.journal.state.study?[desk.book.id,default:[:]][output.id] = value
            }
            .onDisappear { narrator.stop() }
    }
    var footer: some View {
        HStack {
            if !output.evidence.isEmpty {
                Action("Passages","text.quote",.quiet) {
                    if isNote { ref = References.numbers(output.body,count:output.evidence.count).first ?? 1 }
                    else { ref = output.items.indices.contains(index) ? item.citation : 1 }
                }
            }
            Spacer()
            if isNote {
                if editing {
                    Action("Cancel",nil,.quiet) { desk.drafts[desk.book.id.uuidString + output.id.uuidString] = nil; editing = false }
                    Action("Save",nil,.primary) {
                        if let i = desk.book.outputs.firstIndex(where:{ $0.id == output.id }) { desk.book.outputs[i].body = draft.trimmed; desk.save() }
                        desk.drafts[desk.book.id.uuidString + output.id.uuidString] = nil; editing = false
                    }.disabled(draft.trimmed.isEmpty).keyboardShortcut("s")
                } else { Action("Edit","pencil") { editing = true } }
            } else if output.format == .quiz {
                Text(answers.isEmpty ? "No answers yet" : "\(score) of \(answers.count) correct").muted().lineLimit(1)
                IconButton("arrow.counterclockwise","Reset quiz") { answers = [:]; index = 0 }
            } else { CopyButton(desk:desk,title:"Copy Markdown") { output.markdown } }
        }.padding(.vertical,12).padding(.horizontal,13)
    }
    var player: some View {
        HStack(spacing:10) {
            Action(narrator.paused || (!narrator.playing && narrator.cursor > 0) ? "Resume" : narrator.playing ? "Pause":"Play",narrator.playing && !narrator.paused ? "pause.fill":"play.fill",.primary) { narrator.start(output) }.help("Resume from the last spoken line after leaving this overview.")
            IconButton("stop.fill","Stop and rewind") { narrator.stop(); narrator.cursor = 0 }.disabled(!narrator.playing && narrator.cursor == 0)
            Spacer()
            Text("Speed").muted()
            Slider(value:$narrator.rate,in:0.36...0.58).frame(width:104).disabled(narrator.playing).tint(.ink).accessibilityLabel("Playback speed")
        }.padding(.vertical,6)
    }
    var document: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                if isNote {
                    Text(References.format(output.body,count:output.evidence.count)).tint(Color.emphasis)
                        .font(.reading(size)).lineSpacing(5).textSelection(.enabled)
                        .environment(\.openURL,OpenURLAction { url in
                            guard url.scheme == "folio", let n = Int(url.lastPathComponent), n > 0, n <= output.evidence.count else { return .discarded }
                            ref = n
                            return .handled
                        })
                }
                else if output.format == .map { topicMap }
                else if output.format == .faq { questions }
                else if output.format == .timeline { timeline }
                else {
                    if output.format == .table {
                        HStack(spacing:14) {
                            Text("Topic").frame(width:112,alignment:.leading)
                            Text("Detail")
                            Spacer()
                            Text("Ref.")
                        }.font(.sectionLabel).foregroundStyle(Color.muted)
                        Rule()
                    }
                    ForEach(output.items.indices,id:\.self) { i in
                        let row = output.items[i]
                        if output.format == .table {
                            HStack(alignment:.top,spacing:14) {
                                Text(row.heading).font(.ui.weight(.medium)).frame(width:112,alignment:.leading)
                                Text(row.detail).font(.reading(size)).lineSpacing(4).frame(maxWidth:.infinity,alignment:.leading)
                                cite(row)
                            }.textSelection(.enabled)
                            Rule()
                        } else {
                            VStack(alignment:.leading,spacing:9) {
                                HStack(alignment:.top) {
                                    Text(row.heading).font(.system(size:15,weight:.semibold))
                                    Spacer(); cite(row)
                                }
                                Text(row.detail).font(.reading(size)).lineSpacing(5)
                            }.textSelection(.enabled)
                            if output.format == .audio && i != output.items.count-1 { Rule() }
                        }
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,20).padding(.vertical,8)
        }
    }
    private var questions: some View {
        VStack(spacing:0) {
            ForEach(output.items.indices,id:\.self) { i in
                let row = output.items[i]
                let expanded = expandedQuestions.contains(i)
                if i > 0 { Rule() }
                Button {
                    if expanded { expandedQuestions.remove(i) } else { expandedQuestions.insert(i) }
                } label: {
                    HStack(alignment:.firstTextBaseline,spacing:8) {
                        Text(row.heading).font(.heading).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        Image(systemName:expanded ? "chevron.down":"chevron.right").font(.captionUI).foregroundStyle(Color.muted)
                    }.padding(.vertical,13).padding(.horizontal,6)
                }.buttonStyle(HoverStyle()).padding(.horizontal,-6).accessibilityValue(expanded ? "Expanded":"Collapsed")
                if expanded {
                    HStack(alignment:.top,spacing:10) {
                        Text(row.detail).font(.reading(size)).lineSpacing(5).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                        cite(row)
                    }.padding(.bottom,18)
                }
            }
        }
    }
    private var timeline: some View {
        VStack(spacing:0) {
            ForEach(output.items.indices,id:\.self) { i in
                let row = output.items[i]
                HStack(alignment:.top,spacing:12) {
                    VStack(spacing:0) {
                        Circle().fill(Color.muted).frame(width:7,height:7)
                        if i+1 < output.items.count { Rule(vertical:true).padding(.vertical,3) }
                    }.padding(.top,6)
                    VStack(alignment:.leading,spacing:6) {
                        HStack(alignment:.top) {
                            Text(row.heading).font(.heading)
                            Spacer()
                            cite(row)
                        }
                        Text(row.detail).font(.reading(size)).lineSpacing(5)
                    }.textSelection(.enabled).padding(.bottom,24)
                }.fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    func cite(_ item: Item) -> some View {
        Button { ref = item.citation } label: {
            Text("\(item.citation)").font(.captionUI).frame(minWidth:22,minHeight:22).background(Color.track,in:.circle)
        }.buttonStyle(HoverStyle(corner:11)).accessibilityLabel("View passage \(item.citation)").help("View passage \(item.citation)")
    }
    var topicMap: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Connections").font(.captionUI).foregroundStyle(Color.muted)
            VStack(spacing:0) {
                ForEach(output.items.indices,id:\.self) { i in
                    let row = output.items[i]
                    HStack(spacing:0) {
                        Rule().frame(width:18)
                        DisclosureGroup {
                            HStack { Text(row.detail).font(.reading(size)).lineSpacing(4).textSelection(.enabled); cite(row) }.padding(8)
                        } label: { Text(row.heading).font(.ui.weight(.medium)) }
                            .padding(8).tint(Color.ink)
                    }.padding(.vertical,6)
                }
            }.overlay(alignment:.leading) { Rule(vertical:true) }.padding(.leading,7)
        }
    }
    var study: some View {
        VStack(spacing:14) {
            HStack {
                Text("\(index+1) of \(output.items.count)").monospacedDigit().muted()
                Spacer()
                IconButton("chevron.left","Previous") { index -= 1; flipped = false }.disabled(index == 0).keyboardShortcut(.leftArrow,modifiers:[])
                IconButton(index+1 == output.items.count ? "arrow.counterclockwise":"chevron.right",index+1 == output.items.count ? (output.format == .quiz ? "Review from beginning":"Start over"):"Next") { index = (index+1) % output.items.count; flipped = false }.keyboardShortcut(.rightArrow,modifiers:[])
            }
            GeometryReader { proxy in
                Capsule().fill(Color.edge).overlay(alignment:.leading) {
                    Capsule().fill(Color.ink).frame(width:proxy.size.width*CGFloat(index+1)/CGFloat(output.items.count))
                }
            }.frame(height:3).accessibilityHidden(true)
            ScrollView {
                VStack(spacing:output.format == .quiz ? 10:19) {
                    Text(item.heading).font(.system(size:output.format == .quiz ? 17:21,weight:.medium)).multilineTextAlignment(output.format == .quiz ? .leading:.center).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:output.format == .quiz ? .leading:.center).padding(.bottom,6)
                    if output.format == .quiz {
                        ForEach(Array(Set((item.distractors ?? [])+[item.detail])).sorted(),id:\.self) { answer in
                            let revealed = answers[index] != nil
                            let correct = answer == item.detail
                            let chosen = answers[index] == answer
                            Button { if !revealed { answers[index] = answer } } label: {
                                HStack(spacing:10) {
                                    Image(systemName:revealed && correct ? "checkmark.circle.fill" : chosen ? "xmark.circle.fill":"circle")
                                        .foregroundStyle(revealed && correct ? Color.good : chosen ? .danger:.faint)
                                    Text(answer).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                                    Spacer()
                                }.padding(12).box(revealed && correct ? .good.opacity(0.08) : chosen ? .danger.opacity(0.08) : .paper,radius:10)
                            }.buttonStyle(HoverStyle()).disabled(revealed)
                                .accessibilityAddTraits(chosen ? .isSelected:[])
                                .accessibilityValue(revealed ? (correct ? "Correct answer" : chosen ? "Incorrect" : "") : "")
                        }
                        if let chosen = answers[index] {
                            HStack { Text(chosen == item.detail ? "Correct":"Review the source").font(.captionUI); cite(item) }
                        }
                    } else {
                        if output.format == .slides || flipped {
                            Text(item.detail).font(.reading(size)).multilineTextAlignment(.center).lineSpacing(6).textSelection(.enabled)
                            cite(item)
                        }
                        if output.format == .cards {
                            Action(flipped ? "Hide answer":"Reveal answer",nil,.primary) { flipped.toggle() }
                        }
                    }
                }.padding(.horizontal,output.format == .quiz ? 0:20).padding(.vertical,output.format == .quiz ? 6:44).frame(maxWidth:.infinity)
            }.id(index).defaultScrollAnchor(output.format == .quiz ? .top : .center,for:.alignment)
                .background(output.format == .quiz ? Color.clear:.paper,in:.rect(cornerRadius:14))
        }.padding(.horizontal,18)
    }
}
