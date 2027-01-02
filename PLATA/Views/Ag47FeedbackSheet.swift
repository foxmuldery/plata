import SwiftUI
import UIKit

enum FeedbackOrigin: String, Identifiable, Sendable {
    case settings, export, photoWrite = "photo_write", captureSave = "capture_save"
    case recipeCard = "recipe_card", contactSheet = "contact_sheet", restore = "restore_purchase"
    var id: String { rawValue }
}

struct FeedbackFailure: Identifiable {
    let origin: FeedbackOrigin
    let message: String
    var id: String { origin.id }
    init(_ origin: FeedbackOrigin, _ message: String) {
        self.origin = origin
        self.message = message
    }
}

private struct FeedbackFailurePresenter: ViewModifier {
    @Binding var failure: FeedbackFailure?
    @State private var destination: FeedbackOrigin?
    var cover: Binding<Bool>

    func body(content: Content) -> some View {
        content
            .alert(item: $failure) { issue in
                Alert(title: Text(issue.message), primaryButton: .default(Text(PlataL10n.translate("发给开发者"))) {
                    HapticEngine.shared.keyClick()
                    cover.wrappedValue = true
                    destination = issue.origin
                }, secondaryButton: .cancel(Text(PlataL10n.translate("关闭"))))
            }
            .sheet(item: $destination, onDismiss: { cover.wrappedValue = false }) { Ag47FeedbackSheet(origin: $0) }
    }
}

extension View {
    func feedbackOnFailure(_ failure: Binding<FeedbackFailure?>, cover: Binding<Bool> = .constant(false)) -> some View {
        modifier(FeedbackFailurePresenter(failure: failure, cover: cover))
    }
}

struct Ag47Feedback: Encodable, Sendable {
    enum Category: String, CaseIterable, Sendable {
        case bug, idea, billing, other
        var title: String {
            switch self {
            case .bug: "遇到问题"
            case .idea: "功能建议"
            case .billing: "购买与授权"
            case .other: "其他留言"
            }
        }
    }

    static let address = "hi@hisscraft.com"
    static let endpoint = URL(string: "https://license.hisscraft.com/api/v1/feedback")!
    let app_id = "ag47"
    let category: String
    let message: String
    let reply_email: String?
    let diagnostics: [String: String]?

    @MainActor
    init(origin: FeedbackOrigin, category: Category, text: String, email: String, includeDevice: Bool) {
        self.category = category.rawValue
        message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let reply = email.trimmingCharacters(in: .whitespacesAndNewlines)
        reply_email = reply.isEmpty ? nil : reply
        diagnostics = includeDevice ? [
            "platform": "iOS", "app_version": LaunchDiagnosticsLogger.appVersion,
            "os_version": UIDevice.current.systemVersion, "device_model": LaunchDiagnosticsLogger.deviceModel,
            "locale": PlataL10n.currentResolvedLocale.rawValue, "context": origin.rawValue
        ] : nil
    }

    var validEmail: Bool {
        guard let reply_email else { return true }
        return reply_email.utf16.count <= 254 && reply_email.range(
            of: #"^[^\s@<>()\[\]\\,;:"]+@[^\s@<>()\[\]\\,;:"]+\.[^\s@<>()\[\]\\,;:"]{2,}$"#,
            options: .regularExpression) != nil
    }

    var valid: Bool { (4...2000).contains(message.utf16.count) && validEmail }

    var mailURL: URL? {
        var parts = [message]
        if let reply_email { parts.append("Reply: " + reply_email) }
        if let diagnostics { parts.append(diagnostics.sorted { $0.key < $1.key }.map { $0.value }.joined(separator: " · ")) }
        var url = URLComponents()
        url.scheme = "mailto"
        url.path = Self.address
        url.queryItems = [.init(name: "subject", value: "[Ag47] " + category),
                          .init(name: "body", value: parts.joined(separator: "\n\n"))]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.url
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    func submit(using configuration: URLSessionConfiguration = .ephemeral) async -> Bool {
        guard valid else { return false }
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("Ag47", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            request.httpBody = try JSONEncoder().encode(self)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return false }
            if data.isEmpty { return true }
            struct Receipt: Decodable { let ok: Bool; let forwarded: Bool? }
            let receipt = try JSONDecoder().decode(Receipt.self, from: data)
            return receipt.ok && receipt.forwarded != false
        } catch { return false }
    }
}

struct Ag47FeedbackSheet: View {
    let origin: FeedbackOrigin
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var l10n = PlataL10n.shared
    @State private var category: Ag47Feedback.Category
    @State private var text = ""
    @State private var email = ""
    @State private var includeDevice = true
    @State private var showDeviceDetails = false
    private let openDiagnostics: (() -> Void)?
    @State private var sending = false
    @State private var sent = false
    @State private var fallback = false
    @State private var copied = false
    @State private var mailUnavailable = false
    private enum Field { case message, reply }
    @FocusState private var editing: Field?

    init(origin: FeedbackOrigin, openDiagnostics: (() -> Void)? = nil) {
        self.origin = origin
        self.openDiagnostics = openDiagnostics
        _category = State(initialValue: origin == .restore ? .billing : .bug)
    }

    private var draft: Ag47Feedback {
        Ag47Feedback(origin: origin, category: category, text: text, email: email, includeDevice: includeDevice)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                CrimsonPilotDot()
                Text(l10n.tr("反馈给开发者")).font(.headline)
                Spacer()
                Button(l10n.tr(sent ? "完成" : "关闭")) { dismiss() }
                    .frame(minWidth: 44, minHeight: 44).disabled(sending)
            }
            .padding(.horizontal, 18).padding(.vertical, 6)
            .background(PlataColors.anodizedDeckMid)
            if sent {
                Spacer()
                Image(systemName: "checkmark.seal").font(.largeTitle)
                Text(l10n.tr("反馈已发送")).font(.headline).padding()
                Text(Ag47Feedback.address).font(.footnote.monospaced())
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            form.disabled(sending)
                            if fallback { recovery.disabled(sending) }
                            Button(action: send) {
                                HStack {
                                    if sending { ProgressView().tint(.white) } else { Image(systemName: "paperplane.fill") }
                                    Text(l10n.tr("发送反馈")).font(.headline)
                                }
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(SculptedKeyBackground(cornerRadius: 12, isCrimsonAccented: draft.valid))
                            }
                            .buttonStyle(MachinedButtonStyle()).disabled(!draft.valid || sending)
                            .opacity(draft.valid ? 1 : 0.55).id("send")
                            helpLinks.disabled(sending)
                        }.padding(18)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: fallback) { _, visible in
                        if visible { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo("send", anchor: .bottom) } }
                    }
                }
            }
        }
        .foregroundStyle(PlataColors.engravedLabel)
        .background(PlataColors.anodizedChassis.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(sending || (!sent && (!text.isEmpty || !email.isEmpty)))
    }

    @ViewBuilder private var form: some View {
        LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 9) {
            ForEach(Ag47Feedback.Category.allCases, id: \.self) { item in
                let chosen = item == category
                Button {
                    HapticEngine.shared.keyClick()
                    category = item
                } label: {
                    HStack(spacing: 5) {
                        if chosen { Image(systemName: "checkmark").foregroundStyle(PlataColors.crimsonReadout) }
                        Text(l10n.tr(item.title)).font(.subheadline.weight(.medium))
                    }.padding(.horizontal, 5).frame(maxWidth: .infinity, minHeight: 46)
                        .background(SculptedKeyBackground(cornerRadius: 9, isDepressed: chosen))
                }.buttonStyle(MachinedButtonStyle()).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(l10n.tr("反馈内容"))
                Spacer()
                Text("\(draft.message.utf16.count) / 4–2000").monospacedDigit()
                    .foregroundStyle(draft.message.utf16.count > 2000 ? PlataColors.crimsonReadout : PlataColors.satinSilverMid)
            }.font(.footnote)
            TextEditor(text: $text).focused($editing, equals: .message).scrollContentBackground(.hidden)
                .frame(height: 118).padding(8).cncRecessedWell().accessibilityLabel(l10n.tr("反馈内容"))
        }
        TextField("", text: $email, prompt: Text(l10n.tr("回复邮箱（选填）")).foregroundColor(PlataColors.dimEngraving))
            .accessibilityLabel(l10n.tr("回复邮箱（选填）"))
            .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
            .focused($editing, equals: .reply).submitLabel(.done).onSubmit { editing = nil }
            .padding(.horizontal, 12).frame(minHeight: 48).cncRecessedWell()
        if !draft.validEmail { Text(l10n.tr("请检查邮箱地址")).foregroundStyle(PlataColors.crimsonReadout).font(.footnote) }
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    HapticEngine.shared.keyClick()
                    showDeviceDetails.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Text(l10n.tr("附带诊断信息"))
                        if includeDevice {
                            Image(systemName: showDeviceDetails ? "chevron.down" : "chevron.forward")
                                .font(.caption).foregroundStyle(PlataColors.satinSilverMid)
                        }
                    }.font(.subheadline).frame(minHeight: 44)
                }
                .disabled(!includeDevice)
                .accessibilityValue(l10n.tr(showDeviceDetails ? "收起" : "展开"))
                if showDeviceDetails, let d = draft.diagnostics {
                    Text(["app_version","platform","os_version","device_model","locale","context"].compactMap { d[$0] }.joined(separator: " · "))
                        .font(.caption.monospaced()).foregroundStyle(PlataColors.satinSilverMid)
                }
            }
            Spacer()
            MachinedKnurledToggleSwitch(isOn: $includeDevice) { enabled in
                if !enabled { showDeviceDetails = false }
                HapticEngine.shared.switchSnap()
            }
                .frame(minWidth: 44, minHeight: 44).accessibilityLabel(l10n.tr("附带诊断信息"))
                .accessibilityValue(includeDevice ? l10n.tr("已开启") : l10n.tr("已关闭"))
        }
        Text(l10n.tr("仅用于排查和回复") + " · " + Ag47Feedback.address)
            .font(.footnote).foregroundStyle(PlataColors.satinSilverMid)
    }

    private var helpLinks: some View {
        HStack(spacing: 16) {
            Button {
                editing = nil
                HapticEngine.shared.keyClick()
                AppReviewPrompter.shared.openSupportPage()
            } label: {
                Label(l10n.tr("技术支持"), systemImage: "arrow.up.right").frame(minHeight: 44)
            }
            if let openDiagnostics {
                Spacer(minLength: 0)
                Button {
                    editing = nil
                    HapticEngine.shared.keyClick()
                    openDiagnostics()
                } label: {
                    Label(l10n.tr("高级诊断"), systemImage: "waveform.path.ecg").frame(minHeight: 44)
                }
            }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(PlataColors.satinSilverMid)
        .buttonStyle(.plain)
    }

    private var recovery: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(l10n.tr("未能确认发送，内容已保留")).font(.subheadline.weight(.medium))
            Button(l10n.tr("改用本机邮箱发送")) {
                if let url = draft.mailURL { openURL(url) { accepted in mailUnavailable = !accepted } }
            }.frame(minHeight: 44)
            if mailUnavailable { Text(Ag47Feedback.address).textSelection(.enabled).font(.footnote.monospaced()) }
            Button(l10n.tr(copied ? "已复制" : "复制邮箱")) {
                UIPasteboard.general.string = Ag47Feedback.address
                HapticEngine.shared.keyClick()
                copied = true
            }.frame(minHeight: 44)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).cncRecessedWell()
    }

    private func send() {
        guard !sending, draft.valid else { return }
        editing = nil
        sending = true
        HapticEngine.shared.keyClick()
        let payload = draft
        Task {
            let accepted = await payload.submit()
            sending = false
            if accepted {
                HapticEngine.shared.filmLoadConfirm()
                sent = true
            } else { fallback = true }
        }
    }
}
