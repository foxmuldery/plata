import SwiftUI

struct AlbumSession: Identifiable {
    let id = UUID()
    let files: [URL]
    let exporter: AlbumExporter
}

struct AlbumSheet: View {
    let session: AlbumSession
    let authorize: () -> Bool
    let didExport: @MainActor () -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = PlataL10n.shared
    @State private var draft: AlbumDraft
    @State private var focused: URL?
    @State private var page = AlbumPage.cover
    @State private var bookStyle = AlbumStyle.warm
    @State private var printStyle = AlbumStyle.darkGrid
    @State private var naming = AlbumNaming.styled
    @State private var date = Date()
    @State private var proof: UIImage?
    @State private var proofFailed = false
    @State private var failed = false
    @State private var job: Task<Void, Never>?
    @State private var output: Output?
    private struct Output: Identifiable { let id: URL }
    private struct Request: Equatable { let draft: AlbumDraft; let page: AlbumPage }
    private let ivory = Color(red: 0.93, green: 0.90, blue: 0.85)
    private let gold = Color(red: 232 / 255, green: 201 / 255, blue: 126 / 255)
    private var tr: (String) -> String { l10n.tr }
    private var request: Request {
        var copy = draft
        copy.style = page == .poster ? printStyle : bookStyle
        copy.title = copy.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if copy.title.isEmpty { copy.title = tr("影集") }
        return Request(draft: copy, page: page)
    }

    init(session: AlbumSession, authorize: @escaping () -> Bool, didExport: @escaping @MainActor () -> Void) {
        self.session = session
        self.authorize = authorize
        self.didExport = didExport
        _draft = State(initialValue: AlbumDraft(files: session.files, preferredCover: session.files.first))
        _focused = State(initialValue: session.files.first)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                if draft.files.isEmpty {
                    ContentUnavailableView(tr("影集"), systemImage: "star", description: Text(tr("先在装裱室点亮底片下方的星标。")))
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            Picker(tr("预览"), selection: Binding(get: { page == .poster }, set: { page = $0 ? .poster : .cover })) {
                                Text("PDF  ·  A4").tag(false)
                                Text("JPG  ·  4096 px").tag(true)
                            }.pickerStyle(.segmented)
                            options
                            TextField(tr("影集标题"), text: $draft.title, prompt: Text(tr("影集标题")).foregroundColor(ivory.opacity(0.72)))
                                .accessibilityLabel(tr("影集标题")).font(.title3.weight(.medium))
                                .onChange(of: draft.title) { _, text in draft.title = String(text.prefix(40)) }
                                .submitLabel(.done)
                            Text(naming.filename(request.draft, styleName: tr(request.draft.style.rawValue), date: date))
                                .font(.footnote.monospaced()).foregroundStyle(ivory.opacity(0.78))
                                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                            ZStack {
                                if let proof {
                                    Image(uiImage: proof).resizable().scaledToFit().accessibilityLabel(tr("预览"))
                                } else if proofFailed {
                                    Text(tr("底片读取失败"))
                                } else if !draft.selection.isEmpty {
                                    ProgressView()
                                } else { Text(tr("选入影集")) }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: min(570, max(270, geo.size.height * 0.40)))
                            .task(id: request) { await updateProof(request) }
                            if page != .poster {
                                HStack {
                                    Button(tr("封面")) { page = .cover }
                                    Spacer()
                                    Text("\(draft.selection.count) / \(draft.files.count)").monospacedDigit().foregroundStyle(ivory)
                                    Spacer()
                                    Button(tr("联系印样")) { page = .index }
                                }.font(.subheadline).frame(minHeight: 44)
                            }
                            filmstrip
                            if let focused { controls(focused) }
                            Text(tr("整本使用当前黑白显影设置，保留每张底片的原始构图。"))
                                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(20)
                    }.scrollDismissesKeyboard(.interactively)
                }
            }
            .background(Color(red: 0.09, green: 0.08, blue: 0.07).ignoresSafeArea())
            .navigationTitle(tr("影集")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("关闭")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("导出")) { export() }.disabled(draft.selection.isEmpty || job != nil)
                }
            }
        }
        .preferredColorScheme(.dark).tint(gold)
        .disabled(job != nil).interactiveDismissDisabled(job != nil)
        .overlay {
            if let job {
                ZStack {
                    Color.black.opacity(0.76).ignoresSafeArea()
                    VStack(spacing: 18) {
                        ProgressView(tr("正在导出"))
                        Button(tr("取消")) { job.cancel() }
                    }
                }
            }
        }
        .onDisappear { job?.cancel() }
        .alert(tr("影集导出失败，请检查底片和可用空间。"), isPresented: $failed) {
            Button(tr("关闭"), role: .cancel) {}
        }
        .sheet(item: $output) { result in
            AlbumShare(url: result.id, didExport: didExport)
        }
    }

    private var options: some View {
        HStack(spacing: 14) {
            Menu {
                Picker(tr("款式"), selection: page == .poster ? $printStyle : $bookStyle) {
                    ForEach(AlbumStyle.allCases.filter { $0.poster == (page == .poster) }, id: \.self) { style in
                        Text(tr(style.rawValue)).tag(style)
                    }
                }
            } label: {
                optionLabel("款式", request.draft.style.rawValue)
            }
            Menu {
                Picker(tr("文件命名"), selection: $naming) {
                    ForEach(AlbumNaming.allCases, id: \.self) { rule in
                        Text(tr(rule.rawValue)).tag(rule)
                    }
                }
            } label: {
                optionLabel("文件命名", naming.rawValue)
            }
        }
    }

    private func optionLabel(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr(label)).font(.caption).foregroundStyle(ivory.opacity(0.76))
            HStack {
                Text(tr(value)).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                Spacer(minLength: 2)
                Image(systemName: "chevron.down").font(.caption2)
            }
        }.fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }

    private var filmstrip: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(draft.files, id: \.self) { url in
                        Button {
                            focused = url
                            if page != .poster && !draft.excluded.contains(url) { page = .print(url) }
                        } label: {
                            AlbumThumb(url: url, exporter: session.exporter)
                                .opacity(draft.excluded.contains(url) ? 0.32 : 1)
                                .overlay(alignment: .topTrailing) {
                                    if draft.cover == url { Image(systemName: "book.closed.fill").padding(3).background(.black.opacity(0.7)) }
                                }
                                .padding(3)
                                .overlay(Rectangle().stroke(focused == url ? gold : Color.clear, lineWidth: 1.5))
                        }
                        .id(url)
                        .accessibilityLabel("\(tr("预览")) \((draft.files.firstIndex(of: url) ?? 0) + 1)")
                        .accessibilityAddTraits(focused == url ? .isSelected : [])
                    }
                }.padding(2)
            }.onChange(of: draft.files) { _, _ in if let focused { scroll.scrollTo(focused, anchor: .center) } }
        }
    }

    private func controls(_ file: URL) -> some View {
        let included = !draft.excluded.contains(file)
        return HStack(spacing: 4) {
            Button {
                if included {
                    draft.excluded.insert(file)
                    if page == .print(file) { page = .cover }
                } else {
                    draft.excluded.remove(file)
                    if page != .poster { page = .print(file) }
                }
            } label: {
                Image(systemName: included ? "checkmark.circle.fill" : "circle").frame(width: 44, height: 44)
            }.accessibilityLabel(tr(included ? "从影集移除" : "选入影集"))
            Button(tr(draft.cover == file ? "封面" : "设为封面")) {
                draft.preferredCover = file
                if page != .poster { page = .cover }
            }.font(.subheadline).disabled(!included).frame(minHeight: 44)
            Spacer()
            ForEach([-1, 1], id: \.self) { delta in
                Button { draft.move(file, by: delta) } label: {
                    Image(systemName: delta < 0 ? "arrow.backward" : "arrow.forward").frame(width: 44, height: 44)
                }.accessibilityLabel(tr(delta < 0 ? "向前移" : "向后移"))
                    .disabled(file == (delta < 0 ? draft.files.first : draft.files.last))
            }
        }
    }

    private func updateProof(_ request: Request) async {
        proofFailed = false
        proof = nil
        guard !request.draft.selection.isEmpty else { return }
        do {
            try await Task.sleep(for: .milliseconds(130))
            let image = try await session.exporter.proof(request.draft, page: request.page)
            if !Task.isCancelled { proof = image }
        } catch { if !Task.isCancelled { proofFailed = true } }
    }

    private func export() {
        guard job == nil, authorize() else { return }
        let snapshot = request
        let styleName = tr(snapshot.draft.style.rawValue)
        job = Task {
            defer { job = nil }
            do {
                let url = try await session.exporter.export(snapshot.draft, naming: naming, styleName: styleName, date: date)
                if Task.isCancelled { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()); return }
                output = Output(id: url)
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

private struct AlbumThumb: View {
    let url: URL
    let exporter: AlbumExporter
    @State private var image: UIImage?
    var body: some View {
        Color.black.overlay {
            if let image { Image(uiImage: image).resizable().scaledToFit() }
            else { Image(systemName: "photo") }
        }.frame(width: 76, height: 62).task(id: url) { image = try? await exporter.thumbnail(url) }
    }
}

private struct AlbumShare: UIViewControllerRepresentable {
    let url: URL
    let didExport: @MainActor () -> Void
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { [url, didExport] _, completed, _, error in
            if completed && error == nil { Task { @MainActor in didExport() } }
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
