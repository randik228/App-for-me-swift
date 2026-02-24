import SwiftUI

// MARK: - PairGatingView
// Оборачивает любой экран. Если пара не активна — показывает заглушку.

struct PairGatingView<Content: View>: View {
    @EnvironmentObject var pairState: PairStateManager
    @EnvironmentObject var pairSession: PairSession
    @Environment(\.colorScheme) var colorScheme

    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if pairState.isPairActive {
            content
        } else {
            PairWaitingGateView()
        }
    }
}

// MARK: - PairWaitingGateView

struct PairWaitingGateView: View {
    @EnvironmentObject var pairState: PairStateManager
    @EnvironmentObject var pairSession: PairSession
    @Environment(\.colorScheme) var colorScheme

    @State private var copied = false
    @State private var pulse = false

    private var isGirl: Bool { pairSession.selectedGender == "girl" }
    private var accentColor: Color {
        isGirl ? Color(red: 0.55, green: 0.35, blue: 1.0) : .blue
    }
    private var bgColor: Color {
        if isGirl {
            return colorScheme == .dark
                ? Color(red: 0.12, green: 0.08, blue: 0.18)
                : Color(red: 1.0, green: 0.94, blue: 0.97)
        }
        return Color(.systemGroupedBackground)
    }

    var body: some View {
        ZStack {
            bgColor.ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                // Анимированная иконка
                ZStack {
                    Circle()
                        .fill(accentColor.opacity(0.1))
                        .frame(width: 110, height: 110)
                        .scaleEffect(pulse ? 1.15 : 1.0)
                        .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true), value: pulse)
                    Text("💌")
                        .font(.system(size: 52))
                }
                .onAppear { pulse = true }

                VStack(spacing: 8) {
                    Text("Ожидаем партнёра")
                        .font(.title2.bold())
                        .foregroundColor(.primary)
                    Text("Отправь код ниже партнёру,\nчтобы открыть все функции")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }

                // Код приглашения
                if let code = pairState.inviteCode ?? UserDefaults.standard.string(forKey: "pair_invite_code") {
                    VStack(spacing: 12) {
                        Text("Код приглашения")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Text(code)
                            .font(.system(size: 36, weight: .bold, design: .monospaced))
                            .foregroundColor(accentColor)
                            .tracking(8)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                            .background(accentColor.opacity(0.1))
                            .cornerRadius(16)

                        Button {
                            UIPasteboard.general.string = code
                            withAnimation { copied = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                withAnimation { copied = false }
                            }
                        } label: {
                            Label(copied ? "Скопировано ✓" : "Скопировать код", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 28)
                                .padding(.vertical, 12)
                                .background(copied ? Color.green : accentColor)
                                .cornerRadius(12)
                                .animation(.easeInOut(duration: 0.2), value: copied)
                        }
                    }
                }

                // Статус
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Ожидаем подключения…")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.top, 4)

                Spacer()
            }
            .padding(.horizontal, 32)
        }
        .onAppear {
            pairState.startPolling()
        }
    }
}
