private struct PanelView: View {
    let state: State
    var body: some View { EmptyView() }
}

private struct QueueView: View {
    let state: State
    let upNext: Int
    var body: some View { EmptyView() }
}

@main @MainActor
private struct Probe {
    static func fail(_ message: String) -> Never {
        fputs("FAIL \(message)\n", stderr)
        exit(1)
    }

    static func height(_ view: some View, size: DynamicTypeSize) -> CGFloat {
        let renderer = ImageRenderer(content: view.environment(\.dynamicTypeSize, size).environment(\.displayScale, 2))
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(width: 320, height: nil)
        guard let image = renderer.uiImage else { fail("Rendering failed") }
        return image.size.height
    }

    static func main() {
        var state = State(view: .lyrics, paused: true, line: "♪", nextLine: "Next", tracks: [],
                          tab: .controls, title: "Title", artist: "Artist", shuffle: false, repeatMode: 0,
                          timerEndOfTrack: false, trackStart: Date(timeIntervalSince1970: 0),
                          trackEnd: Date(timeIntervalSince1970: 100), pausedAt: 0.5)
        guard SmallView(state: state).lines == ("Title", "Artist") else { fail("Break must show track details") }
        let trackHeight = height(FamilyView(state: state), size: .large)
        state.line = ""
        guard SmallView(state: state).lines == ("Title", "Artist") else { fail("Empty line must show track details") }
        guard height(FamilyView(state: state), size: .large) == trackHeight else { fail("Empty line and break heights differ") }
        state.line = "Verse"
        guard SmallView(state: state).lines == ("Verse", "Next") else { fail("Missing current or next lyric") }
        state.translation = "Translation"
        guard SmallView(state: state).lines == ("Verse", "Translation") else { fail("Translation must precede next lyric") }
        state.view = .queue
        guard SmallView(state: state).lines == ("Title", "Artist") else { fail("Queue must show track details") }
        state.view = .lyrics
        let cjk = String(repeating: "長い歌詞を歌う夜", count: 6)
        let rtl = String(repeating: "كلمات الأغنية ", count: 6)
        let cases: [(String, String, String?)] = [
            ("note", "", nil), ("break", "♪", nil), ("translation", "Verse", "Translation"),
            ("CJK", cjk, rtl), ("RTL", rtl, cjk), ("two lines", "أغنية\nأغنية", "歌詞\n歌詞")
        ]
        var maximum: CGFloat = 0
        for (name, line, translation) in cases {
            state.line = line
            state.nextLine = rtl
            state.translation = translation
            state.noLyrics = line.isEmpty
            for size in [DynamicTypeSize.large, .xxxLarge] {
                var heights: [CGFloat] = []
                for textSize in 0...2 {
                    state.textSize = textSize
                    let card = height(FamilyView(state: state), size: size)
                    guard card > 38 && card <= 160 else { fail("\(name) \(size) \(textSize): \(card)") }
                    heights.append(card)
                    maximum = max(maximum, card)
                }
                print(name, size, heights)
            }
        }
        print("Maximum:", maximum)
        if height(Text("Verse").font(.title2), size: .large) == height(Text("Verse").font(.title2), size: .xxxLarge) {
            print("Host does not scale title2 at xxxLarge; verify Dynamic Type on iOS.")
        }
    }
}
