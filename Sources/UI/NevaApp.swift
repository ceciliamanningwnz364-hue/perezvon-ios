import SwiftUI
import UIKit

public enum NevaTheme {
    public static let primary = Color(red: 0.071, green: 0.188, blue: 0.216)     // #123037
    public static let accent = Color(red: 0.051, green: 0.580, blue: 0.533)      // #0D9488
    public static let mint = Color(red: 0.400, green: 0.925, blue: 0.737)        // #66ECBC
    public static let surface = Color(red: 0.961, green: 0.969, blue: 0.973)     // #F5F7F8
    public static let danger = Color(red: 0.80, green: 0.20, blue: 0.20)
    public static let gold = Color(red: 0.72, green: 0.50, blue: 0.08)

    public static func statusColor(_ status: String) -> Color {
        switch status {
        case "Нужен звонок": return accent
        case "Новая": return .secondary
        case "Не звонить", "Отказ", "Ошибка", "Запрещено", "Ошибка авторизации": return danger
        default: return gold
        }
    }
}

public struct ShareSheetView: UIViewControllerRepresentable {
    public let item: ShareItem

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [item.url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: item.url.deletingLastPathComponent())
        }
        return controller
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

public struct StatusBadge: View {
    public let text: String
    public let color: Color

    public init(_ text: String, color: Color = NevaTheme.accent) {
        self.text = text
        self.color = color
    }

    public var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14))
            .foregroundColor(color)
            .clipShape(Capsule())
    }
}

@main
struct NevaApp: App {
    @State private var entered = false

    var body: some Scene {
        WindowGroup {
            if entered {
                WorkspaceView()
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 78))
                        .foregroundColor(NevaTheme.accent)
                    Text("НЕВА").font(.largeTitle.bold())
                    Text("6.0.1 · Голосовой менеджер").foregroundColor(.secondary)
                    Button("Открыть сценарий") { entered = true }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(NevaTheme.primary)
                    Text("Модели ИИ можно включить после входа.")
                        .font(.footnote).foregroundColor(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(NevaTheme.surface)
                .preferredColorScheme(.light)
            }
        }
    }
}

private struct WorkspaceView: View {
    @StateObject private var vm = NevaViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            ZStack {
                if let err = vm.startupError {
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 44))
                            .foregroundColor(NevaTheme.danger)
                        Text("НЕВА")
                            .font(.title.bold())
                        Text(err)
                            .multilineTextAlignment(.center)
                            .foregroundColor(.secondary)
                            .padding(.horizontal)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(NevaTheme.surface)
                } else {
                    MainTabView(vm: vm)
                        .tint(NevaTheme.primary)
                }

                // Toast banner
                if let toast = vm.toastMessage {
                    VStack {
                        Spacer()
                        Text(toast)
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(NevaTheme.primary.opacity(0.95))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .shadow(radius: 6)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 64)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.easeInOut(duration: 0.2), value: vm.toastMessage)
                    .allowsHitTesting(false)
                }

                // Privacy screen when backgrounded (matching original App.m)
                if scenePhase == .background {
                    Color(.systemBackground)
                        .ignoresSafeArea()
                }
            }
            .preferredColorScheme(.light)
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
                vm.start()
            }
            .onChange(of: scenePhase) { phase in
                UIApplication.shared.isIdleTimerDisabled = (phase == .active)
            }
            .sheet(item: $vm.shareItem) { item in
                ShareSheetView(item: item)
            }
            .sheet(isPresented: $vm.showActivitySheet) {
                CallActivitySheet(vm: vm)
                    .interactiveDismissDisabled(vm.activity.active)
            }
            .alert("НЕВА", isPresented: Binding(
                get: { vm.errorMessage != nil },
                set: { if !$0 { vm.errorMessage = nil } }
            )) {
                Button("ОК", role: .cancel) { vm.errorMessage = nil }
            } message: {
                Text(vm.errorMessage ?? "")
            }
        }
    }
}

struct MainTabView: View {
    @ObservedObject var vm: NevaViewModel

    var body: some View {
        TabView(selection: $vm.selectedTab) {
            ScenarioView(vm: vm)
                .tabItem {
                    Label("Сценарий", systemImage: "text.bubble")
                }
                .tag(0)

            ContactsView(vm: vm)
                .tabItem {
                    Label("Заявки", systemImage: "person.2")
                }
                .badge(vm.book.people.count > 0 ? vm.book.people.count : 0)
                .tag(1)

            SimulatorView(vm: vm)
                .tabItem {
                    Label("Тренажёр", systemImage: "waveform")
                }
                .tag(2)

            TelephonyView(vm: vm)
                .tabItem {
                    Label("Связь", systemImage: "antenna.radiowaves.left.and.right")
                }
                .tag(3)

            MoreMenuView(vm: vm)
                .tabItem {
                    Label("Ещё", systemImage: "ellipsis.circle")
                }
                .badge(vm.unhandledLeadsCount > 0 ? vm.unhandledLeadsCount : 0)
                .tag(4)
        }
    }
}
