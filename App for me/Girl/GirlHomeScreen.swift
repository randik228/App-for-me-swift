import SwiftUI

struct GirlHomeScreen: View {
    @Binding var selectedTab: GirlContentView.GirlTab
    @EnvironmentObject var pairSession: PairSession
    @EnvironmentObject var pairState: PairStateManager
    @StateObject private var vm: GirlHomeViewModel
    @Environment(\.colorScheme) var colorScheme

    private var girlBg: Color {
        colorScheme == .dark
            ? Color(red: 0.12, green: 0.08, blue: 0.18)
            : Color(red: 1.0, green: 0.94, blue: 0.97)
    }

    // Используем pairState.daysTogether как приоритет, fallback на vm
    private var daysTogether: Int {
        let d = pairState.daysTogether
        return d > 0 ? d : vm.daysTogether
    }

    init(selectedTab: Binding<GirlContentView.GirlTab>) {
        self._selectedTab = selectedTab
        let did = UserDefaults.standard.string(forKey: "deviceId") ?? ""
        self._vm = StateObject(wrappedValue: GirlHomeViewModel(deviceId: did))
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Зафиксированный заголовок
                DaysTogetherHeader(days: daysTogether)
                    .padding(.top, 8)
                    .background(girlBg)

                Divider().opacity(0.3)

                // Скроллируемый контент
                ScrollView {
                    VStack(spacing: 16) {
                        AchievementsProgressCard(selectedTab: $selectedTab, vm: vm, daysTogether: daysTogether)
                        StreakCard(vm: vm)
                        ComplimentCard(vm: vm)

                        if let err = vm.errorMessage {
                            Text("⚠️ \(err)")
                                .font(.caption)
                                .foregroundColor(.orange)
                                .padding(.horizontal)
                        }
                        Spacer(minLength: 20)
                    }
                    .padding(.top, 16)
                }
                .refreshable { await vm.load() }
            }
            .background(girlBg.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .task { await vm.load() }
    }
}

// MARK: - Дни вместе

private struct DaysTogetherHeader: View {
    let days: Int
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 12) {
            Text("❤️")
                .font(.system(size: 40))
                .scaleEffect(pulse ? 1.15 : 1.0, anchor: .center)
                .animation(
                    .easeInOut(duration: 1.4)
                    .repeatForever(autoreverses: true),
                    value: pulse
                )
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        pulse = true
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                Text("Мы вместе уже")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(.secondary)
                Text("\(days) \(daysWord(days))")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 8)
    }

    private func daysWord(_ n: Int) -> String {
        let mod10 = n % 10, mod100 = n % 100
        if mod100 >= 11 && mod100 <= 19 { return "дней" }
        switch mod10 {
        case 1: return "день"
        case 2, 3, 4: return "дня"
        default: return "дней"
        }
    }
}

// MARK: - Достижения

private struct AchievementsProgressCard: View {
    @Binding var selectedTab: GirlContentView.GirlTab
    @ObservedObject var vm: GirlHomeViewModel
    let daysTogether: Int
    @State private var showAchievements = false
    @State private var animateBar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Следующее достижение 🏆")
                .font(.system(size: 16, weight: .bold))

            if let next = vm.nextAchievement {
                Text("→ \(next.title) (\(next.unlockDays) дн.)")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(.systemGray5))
                            .frame(height: 10)
                        RoundedRectangle(cornerRadius: 6)
                            .fill(LinearGradient(colors: [.purple, .blue], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(geo.size.width * (animateBar ? vm.achievementProgress : 0), 10), height: 10)
                            .animation(.spring(response: 1.0, dampingFraction: 0.7).delay(0.2), value: animateBar)
                    }
                }
                .frame(height: 10)
                .onAppear { animateBar = true }

                HStack {
                    Text("\(daysTogether) дн.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.purple)
                    Spacer()
                    Text("ещё \(next.unlockDays - daysTogether) дн.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
            } else if vm.achievements.isEmpty {
                // Достижений нет в БД
                VStack(spacing: 6) {
                    Text("Скоро здесь появятся достижения 🌟")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Text("Парень скоро добавит новые достижения")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            } else {
                // Все достижения уже открыты
                Text("Все достижения получены! 🎉")
                    .font(.subheadline)
                    .foregroundColor(.purple)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            Button {
                showAchievements = true
            } label: {
                Text("Достижения 🏆")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(LinearGradient(colors: [.purple, .blue], startPoint: .leading, endPoint: .trailing))
                    .cornerRadius(14)
            }
            .sheet(isPresented: $showAchievements) {
                GirlAchievementsScreen()
            }
        }
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(20)
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }
}

// MARK: - Серия и бонусы

private struct StreakCard: View {
    @ObservedObject var vm: GirlHomeViewModel
    private let maxStreak = 7

    var body: some View {
        VStack(alignment: .center, spacing: 14) {

            Text("Серия внимания 🔥")
                .font(.system(size: 16, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .center)

            Text("Баланс: \(vm.heartsBalance) ❤️")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.blue)

            // Огоньки
            HStack(spacing: 10) {
                ForEach(0..<maxStreak, id: \.self) { idx in
                    FlameView(active: idx < vm.currentStreak)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            // Прогресс текст
            HStack(spacing: 6) {
                Text("Прогресс: \(vm.currentStreak) / \(maxStreak)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("•")
                    .foregroundColor(.secondary)
                Text("Собрано серий: \(vm.heartsBalance / 10)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // Кнопки рядом
            HStack(spacing: 10) {
                Button {
                    Task { await vm.claimDailyBonus() }
                } label: {
                    HStack(spacing: 6) {
                        if vm.claimingDaily {
                            ProgressView().tint(.white).scaleEffect(0.8)
                        }
                        Text(vm.canClaimDaily ? "Забрать +1 ❤️" : "Получено ✓")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(vm.canClaimDaily ? .white : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        vm.canClaimDaily
                            ? LinearGradient(colors: [.purple, .blue], startPoint: .leading, endPoint: .trailing)
                            : LinearGradient(colors: [Color(.systemGray5), Color(.systemGray5)], startPoint: .leading, endPoint: .trailing)
                    )
                    .cornerRadius(14)
                }
                .disabled(!vm.canClaimDaily || vm.claimingDaily)

                Button {
                    Task { await vm.claimWeeklyBonus() }
                } label: {
                    HStack(spacing: 6) {
                        if vm.claimingWeekly {
                            ProgressView().tint(.white).scaleEffect(0.8)
                        }
                        Text("Неделя +3 ❤️")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(vm.currentStreak >= maxStreak ? .white : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        vm.currentStreak >= maxStreak
                            ? LinearGradient(colors: [Color.purple.opacity(0.5), Color.blue.opacity(0.5)], startPoint: .leading, endPoint: .trailing)
                            : LinearGradient(colors: [Color(.systemGray5), Color(.systemGray5)], startPoint: .leading, endPoint: .trailing)
                    )
                    .cornerRadius(14)
                }
                .disabled(vm.currentStreak < maxStreak || vm.claimingWeekly)
            }
        }
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(20)
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }
}

// MARK: - Огонёк

private struct FlameView: View {
    let active: Bool
    @State private var appear = false

    var body: some View {
        Text("🔥")
            .font(.system(size: 28))
            .grayscale(active ? 0 : 1)
            .opacity(active ? (appear ? 1 : 0) : (appear ? 0.35 : 0))
            .scaleEffect(appear ? 1 : 0.5)
            .onAppear {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.6).delay(Double.random(in: 0...0.3))) {
                    appear = true
                }
            }
    }
}

// MARK: - Комплимент

private struct ComplimentCard: View {
    @ObservedObject var vm: GirlHomeViewModel
    @State private var textOpacity: Double = 1

    var body: some View {
        VStack(alignment: .center, spacing: 14) {
            Text("Комплимент дня 💌")
                .font(.system(size: 16, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .center)

            if let c = vm.currentCompliment {
                Text(c.text)
                    .font(.system(size: 15))
                    .italic()
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundColor(.primary)
                    .opacity(textOpacity)
                    .padding(.horizontal, 4)
            } else if vm.isLoading {
                ProgressView()
            } else {
                Text("Комплименты не найдены")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .italic()
            }

            Button {
                withAnimation(.easeInOut(duration: 0.25)) { textOpacity = 0 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    vm.pickRandomCompliment()
                    withAnimation(.easeInOut(duration: 0.25)) { textOpacity = 1 }
                }
            } label: {
                Text("Ещё любви")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(LinearGradient(colors: [.purple, .blue], startPoint: .leading, endPoint: .trailing))
                    .cornerRadius(14)
            }
            .disabled(vm.compliments.isEmpty)
        }
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(20)
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }
}
