import SwiftUI

struct DashboardView: View {

    @EnvironmentObject var viewModel: EventsViewModel
    @StateObject private var reviewVM = TasksReviewViewModel()

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {

                    // MARK: Заголовок
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Сводка")
                                .font(.largeTitle.bold())
                                .foregroundColor(.primary)
                            Text("Обзор активности")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button {
                            Task {
                                await viewModel.loadEvents()
                                await reviewVM.load(deviceId: viewModel.partnerDeviceId)
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color(.secondarySystemBackground))
                                    .frame(width: 36, height: 36)
                                if viewModel.isLoading || reviewVM.isLoading {
                                    ProgressView()
                                        .frame(width: 18, height: 18)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(.primary)
                                }
                            }
                        }
                    }
                    .padding(.top, 8)

                    TopSummaryCard(
                        daysTogether: viewModel.daysTogether,
                        latestBalance: viewModel.latestHeartsBalance,
                        latestStreak: viewModel.latestStreak
                    )

                    // MARK: Статистика
                    HStack(spacing: 12) {
                        StatCard(
                            title: "Бонусы",
                            subtitle: "Ежедневных",
                            value: "\(viewModel.dailyClaimsCount)",
                            icon: "heart.fill",
                            tint: .pink
                        )
                        StatCard(
                            title: "Покупки",
                            subtitle: "Из магазина",
                            value: "\(viewModel.purchasesCount)",
                            icon: "cart.fill",
                            tint: .orange
                        )
                    }

                    // MARK: Последние события
                    if viewModel.lastDailyClaim != nil || viewModel.lastPurchase != nil {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(title: "Последние события", systemImage: "sparkles") {
                                NavigationLink {
                                    EventsScreen()
                                } label: {
                                    HStack(spacing: 4) {
                                        Text("Все события")
                                        Image(systemName: "chevron.right")
                                    }
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(.blue)
                                }
                            }

                            if let lastClaim = viewModel.lastDailyClaim {
                                EventMiniCard(title: "Ежедневный бонус", icon: "gift.fill", tint: .pink, event: lastClaim)
                            }
                            if let lastPurchase = viewModel.lastPurchase {
                                EventMiniCard(title: "Покупка награды", icon: "bag.fill", tint: .orange, event: lastPurchase)
                            }
                        }
                    }

                    // MARK: Проверка заданий
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(
                            title: "Проверка заданий",
                            systemImage: "checkmark.circle"
                        ) {
                            if !reviewVM.reviewItems.isEmpty {
                                Text("\(reviewVM.reviewItems.count) на проверке")
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(.orange)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.12))
                                    .cornerRadius(8)
                            }
                        }

                        if reviewVM.isLoading {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Загружаем задания на проверку...")
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
                        } else if let err = reviewVM.error {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Ошибка загрузки", systemImage: "exclamationmark.triangle.fill")
                                    .font(.subheadline).fontWeight(.semibold)
                                    .foregroundColor(.orange)
                                Text(err)
                                    .font(.footnote).foregroundColor(.secondary)
                                Button("Повторить") {
                                    Task { await reviewVM.load(deviceId: viewModel.partnerDeviceId) }
                                }
                                .buttonStyle(.bordered).padding(.top, 4)
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
                        } else if reviewVM.reviewItems.isEmpty {
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 22))
                                    .foregroundColor(.green.opacity(0.7))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Всё проверено")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    Text("Нет задач на проверку")
                                        .font(.footnote).foregroundColor(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.green.opacity(0.15), lineWidth: 1))
                        } else {
                            VStack(spacing: 10) {
                                ForEach(reviewVM.reviewItems, id: \.id) { t in
                                    ReviewTaskRow(
                                        task: t,
                                        onApprove: {
                                            Task {
                                                await reviewVM.approve(t)
                                                await reviewVM.load(deviceId: viewModel.partnerDeviceId)
                                            }
                                        },
                                        onReject: {
                                            Task {
                                                await reviewVM.reject(t)
                                                await reviewVM.load(deviceId: viewModel.partnerDeviceId)
                                            }
                                        }
                                    )
                                }
                            }
                        }
                    }

                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationBarHidden(true)
            .task {
                viewModel.refreshPartnerDeviceId()
                await reviewVM.load(deviceId: viewModel.partnerDeviceId)
            }
            .onChange(of: viewModel.partnerDeviceId) { _, newId in
                Task { await reviewVM.load(deviceId: newId) }
            }
        }
    }
}

// MARK: - Section Header

private struct SectionHeader<Trailing: View>: View {
    let title: String
    let systemImage: String
    var trailing: (() -> Trailing)?

    init(title: String, systemImage: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.systemImage = systemImage
        self.trailing = trailing
    }

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundColor(.primary)
                .labelStyle(ColoredIconLabelStyle())
            Spacer()
            trailing?()
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
        self.trailing = nil
    }

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundColor(.primary)
                .labelStyle(ColoredIconLabelStyle())
            Spacer()
        }
    }
}

// MARK: - ColoredIconLabelStyle

private struct ColoredIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.blue)
                .frame(width: 28, height: 28)
                .background(Color.blue.opacity(0.1))
                .cornerRadius(7)
            configuration.title
        }
    }
}

// MARK: - TopSummaryCard

struct TopSummaryCard: View {
    let daysTogether: Int
    let latestBalance: Int?
    let latestStreak: Int?

    @EnvironmentObject var pairSession: PairSession

    var body: some View {
        VStack(spacing: 0) {
            // Верхняя часть — дни вместе
            HStack(alignment: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Мы вместе")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.75))
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(daysTogether)")
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Text("дней")
                            .font(.title3.weight(.medium))
                            .foregroundColor(.white.opacity(0.85))
                    }
                }
                Spacer()
                Text("❤️")
                    .font(.system(size: 48))
                    .shadow(color: .pink.opacity(0.5), radius: 10)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 16)

            Divider().background(Color.white.opacity(0.2))

            // Нижняя часть — статы
            HStack(spacing: 0) {
                // Баланс
                VStack(spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.subheadline)
                        .foregroundColor(.pink.opacity(0.9))
                    if let balance = latestBalance {
                        Text("\(balance)")
                            .font(.title3.bold())
                            .foregroundColor(.white)
                        Text("баланс")
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.6))
                    } else {
                        Text("—")
                            .font(.title3.bold()).foregroundColor(.white.opacity(0.5))
                        Text("баланс")
                            .font(.caption2).foregroundColor(.white.opacity(0.5))
                    }
                }
                .frame(maxWidth: .infinity)

                Rectangle()
                    .fill(Color.white.opacity(0.15))
                    .frame(width: 1, height: 36)

                // Серия
                VStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.subheadline)
                        .foregroundColor(.orange.opacity(0.9))
                    if let streak = latestStreak {
                        Text("\(streak)")
                            .font(.title3.bold())
                            .foregroundColor(.white)
                        Text("серия")
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.6))
                    } else {
                        Text("—")
                            .font(.title3.bold()).foregroundColor(.white.opacity(0.5))
                        Text("серия")
                            .font(.caption2).foregroundColor(.white.opacity(0.5))
                    }
                }
                .frame(maxWidth: .infinity)

                Rectangle()
                    .fill(Color.white.opacity(0.15))
                    .frame(width: 1, height: 36)

                // Статус пары
                VStack(spacing: 4) {
                    Image(systemName: pairSession.partnerConnected ? "heart.circle.fill" : "clock.fill")
                        .font(.subheadline)
                        .foregroundColor(pairSession.partnerConnected ? .green.opacity(0.9) : .yellow.opacity(0.9))
                    Text(pairSession.partnerConnected ? "Активна" : "Ожидание")
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text("пара")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 8)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.25, green: 0.3, blue: 0.9), Color(red: 0.7, green: 0.2, blue: 0.6)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(20)
        .shadow(color: Color(red: 0.4, green: 0.2, blue: 0.8).opacity(0.35), radius: 16, x: 0, y: 6)
    }
}

// MARK: - EventMiniCard

struct EventMiniCard: View {
    let title: String
    let icon: String
    let tint: Color
    let event: Event

    @EnvironmentObject var viewModel: EventsViewModel

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(tint.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(tint)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                if let desc = event.friendlyDescription {
                    Text(desc)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                HStack {
                    Text(event.formattedCreatedAt)
                        .font(.caption2).foregroundColor(.secondary)
                    Spacer()
                    Text(viewModel.deviceLabel(for: event.deviceId))
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
        .shadow(color: tint.opacity(0.08), radius: 6, x: 0, y: 2)
    }
}

// MARK: - StatCard

private struct StatCard: View {
    let title: String
    let subtitle: String
    let value: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(tint.opacity(0.12))
                        .frame(width: 32, height: 32)
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(tint)
                }
                Spacer()
            }
            Text(value)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(18)
        .shadow(color: tint.opacity(0.08), radius: 8, x: 0, y: 3)
    }
}

// MARK: - RewardBadge

private struct RewardBadge: View {
    let hearts: Int
    var body: some View {
        if hearts > 0 {
            HStack(spacing: 3) {
                Text("+\(hearts)")
                Image(systemName: "heart.fill")
            }
            .font(.caption2.bold())
            .foregroundColor(.pink)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.pink.opacity(0.12))
            .cornerRadius(8)
        }
    }
}

// MARK: - ReviewTaskRow

private struct ReviewTaskRow: View {
    let task: TaskDTO
    let onApprove: () -> Void
    let onReject: () -> Void

    private var difficultyColor: Color {
        switch task.difficulty {
        case .easy:   return .green
        case .normal: return .orange
        case .hard:   return .red
        }
    }

    private var repeatText: String? {
        task.repeatRule == .none ? nil : "🔁 \(task.repeatRule.title)"
    }

    private var windowText: String? {
        guard let s = task.startsAt, let e = task.endsAt else { return nil }
        let from = s.formatted(date: .abbreviated, time: .shortened)
        let to   = e.formatted(date: .abbreviated, time: .shortened)
        return "⏳ \(from) → \(to)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(task.title.isEmpty ? "(без названия)" : task.title)
                            .font(.subheadline.weight(.semibold))
                        RewardBadge(hearts: task.rewardHearts)
                    }
                    if let desc = task.description, !desc.isEmpty {
                        Text(desc)
                            .font(.footnote).foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
                Text(task.difficulty.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(difficultyColor)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(difficultyColor.opacity(0.1))
                    .cornerRadius(8)
            }

            if windowText != nil || repeatText != nil {
                HStack(spacing: 10) {
                    if let w = windowText {
                        Text(w).font(.caption2).foregroundColor(.orange)
                    }
                    if let r = repeatText {
                        Text(r).font(.caption2).foregroundColor(.secondary)
                    }
                }
            }

            HStack(spacing: 10) {
                Button(action: onReject) {
                    Label("Вернуть", systemImage: "arrow.uturn.backward")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)

                Button(action: onApprove) {
                    Label("Одобрить", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
        .shadow(color: difficultyColor.opacity(0.12), radius: 8, x: 0, y: 3)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(difficultyColor.opacity(0.25), lineWidth: 1)
        )
    }
}

// MARK: - SmallEventRow

struct SmallEventRow: View {
    @EnvironmentObject var viewModel: EventsViewModel
    let event: Event

    var body: some View {
        HStack(spacing: 10) {
            Text(event.friendlyIcon).font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.friendlyTitle)
                    .font(.footnote.weight(.semibold))
                if let desc = event.friendlyDescription {
                    Text(desc)
                        .font(.caption2).foregroundColor(.secondary).lineLimit(1)
                }
                HStack {
                    Text(event.formattedCreatedAt)
                        .font(.caption2).foregroundColor(.secondary)
                    Spacer()
                    Text(viewModel.deviceLabel(for: event.deviceId))
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }
}
