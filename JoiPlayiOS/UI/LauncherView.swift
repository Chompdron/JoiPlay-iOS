import SwiftUI

struct LauncherView: View {
    @EnvironmentObject private var appState: AppState
    @State private var password = ""

    var body: some View {
        TabView {
            Tab("Juegos", systemImage: "books.vertical.fill") { LibraryView() }
            Tab("Motores", systemImage: "cpu") { RuntimesView() }
            Tab("Ajustes", systemImage: "gearshape.fill") { SettingsView() }
        }
        .overlay {
            if let activity = appState.activity { ActivityOverlay(activity: activity) }
        }
        .alert(appState.message?.title ?? "", isPresented: isPresent($appState.message), presenting: appState.message) { message in
            if let title = message.actionTitle {
                Button(title) { message.action() }
                Button("Cancelar", role: .cancel) {}
            } else {
                Button("Aceptar", role: .cancel) {}
            }
        } message: { Text($0.text) }
        .alert("Archivo con contraseña", isPresented: isPresent($appState.passwordRequest), presenting: appState.passwordRequest) { request in
            SecureField("Contraseña", text: $password)
            Button("Importar") {
                appState.retryImport(request, password: password)
                password = ""
            }
            Button("Cancelar", role: .cancel) { password = "" }
        } message: { request in
            Text(request.wasWrong
                ? "La contraseña no es correcta. Prueba con otra para «\(request.url.lastPathComponent)»."
                : "Escribe la contraseña de «\(request.url.lastPathComponent)».")
        }
        .fullScreenCover(item: $appState.openGame) { open in
            GameScreenView(screen: open.screen)
                .ignoresSafeArea()
                .persistentSystemOverlays(.hidden)
        }
    }

    private func isPresent<T>(_ item: Binding<T?>) -> Binding<Bool> {
        Binding { item.wrappedValue != nil } set: { if !$0 { item.wrappedValue = nil } }
    }
}

private struct GameScreenView: UIViewControllerRepresentable {
    let screen: GameScreen

    func makeUIViewController(context: Context) -> UIViewController { screen }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

private struct ActivityOverlay: View {
    let activity: AppState.Activity

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(activity.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if let fraction = activity.fraction {
                    ProgressView(value: min(max(fraction, 0), 1))
                } else {
                    ProgressView()
                }
                if !activity.detail.isEmpty {
                    Text(activity.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(20)
            .frame(maxWidth: 320)
            .background(.regularMaterial, in: .rect(cornerRadius: 16))
            .padding()
        }
    }
}
