import SwiftUI
import UIKit
import UniformTypeIdentifiers

private let lime = Color(red: 0.79, green: 1, blue: 0.28)
private let paper = Color(red: 0.9, green: 0.94, blue: 0.91)
private let ink = Color(red: 0.035, green: 0.065, blue: 0.072)
private let quiet = Color(red: 0.64, green: 0.71, blue: 0.72)

/// A projected disc made of concentric tracks. No images from the game.
struct Platter: View {
    let verified: Bool
    let busy: Bool
    @Environment(\.accessibilityReduceMotion) private var quietMotion
    @State private var spinning = false

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [lime.opacity(0.25), .clear], center: .center,
                                         startRadius: 0, endRadius: 140))
            Canvas { ctx, size in
                let r = min(size.width, size.height) / 2
                ctx.translateBy(x: size.width/2, y: size.height/2)
                for index in 0..<96 {
                    let f = Double(index) / 96
                    let radius = r * (0.27 + 0.62 * f)
                    let gap = index % 9 == 0 ? 0.08 : 0.0
                    let strength = 0.27 + 0.15 * cos(f * 37.0)
                    var path = Path()
                    path.addArc(center: .zero, radius: radius,
                                startAngle: .radians(0.18 + gap),
                                endAngle: .radians(6.1 - gap), clockwise: false)
                    ctx.stroke(path, with: .color(lime.opacity(strength)), lineWidth: 0.7)
                }
                for i in 0..<120 {
                    let a = Double(i) * .pi / 60
                    let rr = r * (i % 5 == 0 ? 0.925 : 0.965)
                    var tick = Path()
                    tick.move(to: CGPoint(x: cos(a) * rr, y: sin(a) * rr))
                    tick.addLine(to: CGPoint(x: cos(a) * r, y: sin(a) * r))
                    ctx.stroke(tick, with: .color(i % 5 == 0 ? lime : paper.opacity(0.28)),
                               lineWidth: i % 5 == 0 ? 1.4 : 0.6)
                }
                for (start, length, radius) in [(16.0, 91.0, 0.90), (134, 158, 0.90), (90, 180, 0.45), (220, 53, 0.73)] {
                    var arc = Path()
                    arc.addArc(center: .zero, radius: radius * r, startAngle: .degrees(start),
                               endAngle: .degrees(start + length), clockwise: false)
                    ctx.stroke(arc, with: .color(lime), lineWidth: 2.5)
                }
            }
            .rotationEffect(.degrees(spinning ? 360 : -24))
            .animation(spinning && !quietMotion ? .linear(duration: 3).repeatForever(autoreverses: false) : nil,
                       value: spinning)
            .onChange(of: busy, initial: true) { _, value in spinning = value }
            Circle().fill(ink).overlay(Circle().stroke(lime.opacity(0.5))).scaleEffect(0.25)
            Image(systemName: verified ? "checkmark" : "opticaldisc")
                .font(.system(size: 24, weight: .semibold)).foregroundStyle(lime)
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

private struct ExportFile: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    }
    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}
}

@MainActor final class DiscSession: ObservableObject {
    enum Phase { case empty, checking, ready, failed }
    @Published private(set) var phase: Phase = .empty
    @Published private(set) var label = ""
    @Published private(set) var problem = ""
    @Published var exportURL: URL?
    @Published var showExport = false
    @Published var showHelp = false
    @Published var pick = false
    @Published var useMetal: Bool
    let supportsMetal: Bool
    private var file: URL?
    private var scoped = false
    private var executable: Data?
    private(set) var launchURL: URL?

    init() {
        let metal = Bundle.main.privateFrameworksURL?.appendingPathComponent("librexgpu-xenos-metal.dylib")
        let available = metal.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        supportsMetal = available
        useMetal = available && !UserDefaults.standard.bool(forKey: "preferVulkan")
    }
    func detect() {
        let url = URL.documentsDirectory.appendingPathComponent("Crysis 3.iso")
        if phase == .empty && FileManager.default.fileExists(atPath: url.path) { open(url) }
    }
    func failed(_ error: Error) {
        problem = error.localizedDescription
        phase = .failed
    }
    func open(_ url: URL) {
        guard phase != .checking else { return }
        if scoped { file?.stopAccessingSecurityScopedResource() }
        file = url
        scoped = url.startAccessingSecurityScopedResource()
        label = url.lastPathComponent
        phase = .checking
        executable = nil
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try Disc.inspect(url)
                }.value
                #if !PLAY
                executable = result.executable
                #endif
                let size = ByteCountFormatter.string(fromByteCount: Int64(result.size), countStyle: .file)
                label = "\(url.lastPathComponent)  ·  \(size)"
                phase = .ready
            } catch {
                failed(error)
            }
            #if !PLAY
            if scoped { url.stopAccessingSecurityScopedResource(); scoped = false }
            #else
            if phase != .ready && scoped { url.stopAccessingSecurityScopedResource(); scoped = false }
            #endif
        }
    }
    func proceed() {
        guard phase == .ready else { return }
        #if PLAY
        UserDefaults.standard.set(!useMetal, forKey: "preferVulkan")
        launchURL = file
        #else
        guard let executable else { return }
        do {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("default.xex")
            try executable.write(to: file, options: [.atomic, .completeFileProtection])
            exportURL = file
            showExport = true
        } catch { failed(error) }
        #endif
    }
    func finishExport() {
        if let url = exportURL { try? FileManager.default.removeItem(at: url) }
        exportURL = nil
    }
}

struct Console: View {
    @ObservedObject var session: DiscSession
    private var verified: Bool { session.phase == .ready }
    private var busy: Bool { session.phase == .checking }

    private var topBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "circle.hexagongrid.fill").foregroundStyle(lime)
            Text("CRSSIPHN").tracking(2.3).font(.system(size: 14, weight: .black, design: .rounded))
            Spacer()
            Button { session.showHelp = true } label: {
                Image(systemName: "questionmark.circle").font(.title2).frame(width: 44, height: 44)
            }.accessibilityLabel("Инструкция")
        }
    }

    private var heading: String {
        switch session.phase {
        case .empty: return "Crysis 3"
        case .checking: return "Проверка ISO"
        case .ready: return "Версия подходит"
        case .failed: return "Ошибка проверки"
        }
    }
    private var detail: String {
        switch session.phase {
        case .empty:
            #if PLAY
            return "Выберите свой образ Xbox 360 в «Файлах». На время игры он должен оставаться доступным."
            #else
            return "Выберите ISO для Xbox 360, чтобы проверить версию и сохранить файл для сборки. Образ останется на iPhone."
            #endif
        case .checking: return "Читаем каталог диска и сверяем SHA-256 файла default.xex."
        case .ready: return session.label
        case .failed: return session.problem
        }
    }
    private var action: String {
        if busy { return "Проверяем…" }
        if !verified { return session.phase == .failed ? "Выбрать другой ISO" : "Выбрать ISO" }
        #if PLAY
        return "Запустить игру"
        #else
        return "Сохранить default.xex"
        #endif
    }
    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if PLAY
            Text("ИГРА   /   ARM64")
            #else
            Text("ПОДГОТОВКА ДИСКА")
            #endif
            Text(heading)
                .font(.system(size: 39, weight: .bold, design: .rounded))
                .foregroundStyle(paper).lineLimit(2).minimumScaleFactor(0.7)
            Text(detail).font(.body).foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true)
            Divider().overlay(quiet.opacity(0.3)).padding(.vertical, 4)
            HStack {
                Text("MEDIA ID").foregroundStyle(quiet)
                Spacer()
                Text(Disc.media).foregroundStyle(verified ? lime : paper).textSelection(.enabled)
            }
            #if PLAY
            if session.supportsMetal {
                Picker("Графика", selection: $session.useMetal) {
                    Text("Metal").tag(true)
                    Text("Vulkan").tag(false)
                }.pickerStyle(.segmented)
            } else { Text("VULKAN   /   MOLTENVK") }
            #endif
            Button {
                if verified { session.proceed() } else { session.pick = true }
            } label: {
                HStack {
                    if busy { ProgressView().tint(ink) }
                    Text(action).font(.headline)
                    Spacer()
                    Image(systemName: verified ? "arrow.right" : "folder")
                }
                .padding(.horizontal, 20).frame(minHeight: 56)
                .foregroundStyle(ink).background(lime, in: RoundedRectangle(cornerRadius: 17))
            }.disabled(busy).buttonStyle(.plain).padding(.top, 6)
            if verified {
                Button("Выбрать другой ISO") { session.pick = true }
                    .font(.subheadline).frame(maxWidth: .infinity, minHeight: 44)
            }
        }.font(.system(size: 13, weight: .medium, design: .monospaced)).foregroundStyle(lime)
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > 600 && proxy.size.width > proxy.size.height
            VStack(spacing: 0) {
                topBar.padding(.top, 6)
                ScrollView(showsIndicators: false) {
                    let layout = wide ? AnyLayout(HStackLayout(spacing: 42)) : AnyLayout(VStackLayout(spacing: 28))
                    layout {
                        Platter(verified: verified, busy: busy)
                            .frame(maxWidth: wide ? min(300, proxy.size.width * 0.34) : 300,
                                   maxHeight: max(130, min(310, proxy.size.height * (wide ? 0.63 : 0.35))))
                        controls.frame(maxWidth: 460)
                    }.frame(maxWidth: .infinity, minHeight: max(0, proxy.size.height - 86))
                     .padding(.vertical, 12)
                }
            }.padding(.horizontal, wide ? 32 : 24)
        }
        .background(LinearGradient(colors: [Color(red: 0.067, green: 0.135, blue: 0.14), ink],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
        .foregroundStyle(paper).tint(lime).preferredColorScheme(.dark)
        .onAppear { session.detect() }
        .fileImporter(isPresented: $session.pick, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): session.open(url)
            case .failure(let error): session.failed(error)
            }
        }
        .sheet(isPresented: $session.showExport, onDismiss: session.finishExport) {
            if let url = session.exportURL { ExportFile(file: url).ignoresSafeArea() }
        }
        .sheet(isPresented: $session.showHelp) {
            NavigationStack {
                List {
                    Section("Образ Xbox 360") {
                        Text("Сохраните свой ISO на iPhone. Поддерживается издание USA/Europe (EN/FR), версия 0.0.0.2, Media ID 23955AA4. Проверяется только default.xex.")
                        Text("Можно также поместить Crysis 3.iso в папку приложения и открыть его заново.")
                    }
                    #if PLAY
                    Section("Запуск") {
                        Text("Выберите образ и нажмите «Запустить игру». Для Metal используется прямой драйвер. На других сборках доступен Vulkan через MoltenVK.")
                        Text("После выбора не перемещайте образ до выхода из игры. Сохраняйте резервные копии прогресса.")
                    }
                    #else
                    Section("Как получить игру") {
                        Text("Это подготовительная версия. Для сборки сохраните default.xex в «Файлы».")
                        Text("В своём закрытом репозитории приложите этот файл к релизу с тегом game-input. Затем в Actions выберите Crssiphn · iPhone → Run workflow → game.")
                        Text("Установите полученный игровой IPA и выберите тот же ISO. Образ в GitHub не нужен.")
                    }
                    #endif
                }
                .navigationTitle("Инструкция").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Готово") { session.showHelp = false } }
            }
        }
    }
}

#if !PLAY
@main
struct Preparation: App {
    @StateObject private var session = DiscSession()
    var body: some Scene { WindowGroup { Console(session: session) } }
}
#endif
