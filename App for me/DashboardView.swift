import SwiftUI

struct DashboardView: View {

    @EnvironmentObject var viewModel: EventsViewModel
    @StateObject private var reviewVM = TasksReviewViewModel()

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {

                    // 🔝 Верхняя summary-карточка
                    TopSummaryCard(
                        daysTogether: viewModel.daysTogether,
                        deviceName: viewModel.trackedDeviceDisplayName,
                        latestBalance: viewModel.latestHeartsBalance,
                        latestStreak: viewModel.latestStreak
                    )

                    // 📊 Статистика в два столбца
                    HStack(spacing: 12) {
                        StatCard(
                            title: "Сердечки",
                            subtitle: "Всего бонусов",
                            value: "\(viewModel.dailyClaimsCount)",
                            icon: "heart.fill",
                            tint: .pink
                        )
                        StatCard(
                            title: "Активность",
                            subtitle: "Покупки",
                            value: "\(viewModel.purchasesCount)",
                            icon: "cart.fill",
                            tint: .orange
                        )
                    }

                    // 🎁 Недавние важные моменты
                    if viewModel.lastDailyClaim != nil || viewModel.lastPurchase != nil {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Последние события")
                                    .font(.headline)
                                Spacer()
                                NavigationLink {
                                    EventsScreen()
                                } label: {
                                    Text("см. все")
                                        .font(.subheadline)
                                }
                            }

                            if let lastClaim = viewModel.lastDailyClaim {
                                EventMiniCard(
                                    title: "Ежедневный бонус",
                                    icon: "gift.fill",
                                    tint: .pink,
                                    event: lastClaim
                                )
                            }

                            if let lastPurchase = viewModel.lastPurchase {
                                EventMiniCard(
                                    title: "Покупка награды",
                                    icon: "bag.fill",
                                    tint: .orange,
                                    event: lastPurchase
                                )
                            }
                        }
                    }

                    // ✅ Проверка заданий (заменяет блок "Последние действия")
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Проверка заданий")
                            .font(.headline)

                        if reviewVM.isLoading {
                            HStack {
                                ProgressView()
                                Text("Загружаем задания на проверку...")
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color(.secondarySystemBackground))
                            )
                        } else if let err = reviewVM.error {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Ошибка")
                                    .font(.subheadline)
                                Text(err)
                                    .font(.footnote)
                                    .foregroundColor(.red)
                                Button("Повторить") {
                                    Task { await reviewVM.load(deviceId: viewModel.trackedDeviceId) }
                                }
                                .buttonStyle(.bordered)
                                .padding(.top, 4)
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color(.secondarySystemBackground))
                            )
                        } else if reviewVM.reviewItems.isEmpty {
                            Text("Пока нет задач на проверку")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Color(.secondarySystemBackground))
                                )
                        } else {
                            VStack(spacing: 10) {
                                ForEach(reviewVM.reviewItems, id: \.id) { t in
                                    ReviewTaskRow(
                                        task: t,
                                        onApprove: {
                                            Task {
                                                await reviewVM.approve(t)
                                                await reviewVM.load(deviceId: viewModel.trackedDeviceId)
                                            }
                                        },
                                        onReject: {
                                            Task {
                                                await reviewVM.reject(t)
                                                await reviewVM.load(deviceId: viewModel.trackedDeviceId)
                                            }
                                        }
                                    )
                                }
                            }
                        }
                    }

                    Spacer(minLength: 20)
                }
                .padding()
            }
            .navigationTitle("Сводка")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        if viewModel.isLoading || reviewVM.isLoading {
                            ProgressView()
                        }
                        Button {
                            Task {
                                await viewModel.loadEvents()
                                await reviewVM.load(deviceId: viewModel.trackedDeviceId)
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .task {
                await reviewVM.load(deviceId: viewModel.trackedDeviceId)
            }
            .onChange(of: viewModel.trackedDeviceId) { _, newId in
                Task { await reviewVM.load(deviceId: newId) }
            }
        }
    }
}

// 🔝 Верхняя карточка
struct TopSummaryCard: View {
    let daysTogether: Int
    let deviceName: String
    let latestBalance: Int?
    let latestStreak: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Мы вместе")
                .font(.callout)
                .foregroundColor(.secondary)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(daysTogether)")
                    .font(.system(size: 40, weight: .bold))
                Text("дней")
                    .font(.title3)
            }

            if let balance = latestBalance {
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill")
                        .foregroundColor(.pink)
                    Text("Баланс: \(balance)")
                        .font(.subheadline)
                }
            } else {
                Text("Баланс сердечек пока неизвестен")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            if let streak = latestStreak {
                Text("Текущая серия: \(streak) дней подряд")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            Divider()
                .padding(.vertical, 4)

            HStack {
                Image(systemName: "iphone")
                    .foregroundColor(.blue)
                Text("Отслеживаемое устройство: \(deviceName)")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(Color(.secondarySystemBackground))
                .shadow(color: Color.black.opacity(0.07), radius: 10, x: 0, y: 4)
        )
    }
}

// 🎁 Мини-карточка события
struct EventMiniCard: View {
    let title: String
    let icon: String
    let tint: Color
    let event: Event

    @EnvironmentObject var viewModel: EventsViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.15))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .foregroundColor(tint)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline)
                    .bold()

                if let desc = event.friendlyDescription {
                    Text(desc)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Text(event.formattedCreatedAt)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(viewModel.deviceName(for: event.deviceId))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.secondarySystemBackground))
        )
    }
}

// 📊 Карточка статистики
private struct StatCard: View {
    let title: String
    let subtitle: String
    let value: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundColor(tint)
                Text(title)
                    .font(.subheadline)
            }
            Text(value)
                .font(.title2)
                .bold()
            Text(subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(.secondarySystemBackground))
        )
    }
}

// 🔖 Бейдж награды
private struct RewardBadge: View {
    let hearts: Int
    var body: some View {
        if hearts > 0 {
            HStack(spacing: 4) {
                Text("+\(hearts)")
                Image(systemName: "heart.fill")
            }
            .font(.caption2)
            .foregroundColor(.red)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.red.opacity(0.12))
            .cornerRadius(6)
            .accessibilityLabel("Награда \(hearts) сердечек")
        }
    }
}

// 🧾 Карточка задачи на проверке
private struct ReviewTaskRow: View {
    let task: TaskDTO
    let onApprove: () -> Void
    let onReject: () -> Void

    private var repeatText: String? {
        task.repeatRule == .none ? nil : "🔁 \(task.repeatRule.title)"
    }

    private var windowText: String? {
        guard let s = task.startsAt, let e = task.endsAt else { return nil }
        let from = s.formatted(date: .abbreviated, time: .shortened)
        let to = e.formatted(date: .abbreviated, time: .shortened)
        return "⏳ \(from) → \(to)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                // Заголовок + бейдж награды
                HStack(spacing: 8) {
                    Text(task.title.isEmpty ? "(без названия)" : task.title)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    RewardBadge(hearts: task.rewardHearts) // 👈 награда рядом с названием
                }

                Spacer()

                Text(task.difficulty.title)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            if let desc = task.description, !desc.isEmpty {
                Text(desc)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 12) {
                if let w = windowText {
                    Text(w)
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
                if let r = repeatText {
                    Text(r)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            HStack {
                Button {
                    onReject()
                } label: {
                    Label("Вернуть", systemImage: "arrow.uturn.backward")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    onApprove()
                } label: {
                    Label("Одобрить", systemImage: "checkmark.circle.fill")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(.secondarySystemBackground))
        )
    }
}

// 📝 Маленькая строка события (оставлена, но секция "Последние действия" удалена)
struct SmallEventRow: View {
    @EnvironmentObject var viewModel: EventsViewModel
    let event: Event

    var body: some View {
        HStack(spacing: 8) {
            Text(event.friendlyIcon)
                .font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.friendlyTitle)
                    .font(.footnote)
                    .fontWeight(.semibold)
                if let desc = event.friendlyDescription {
                    Text(desc)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                HStack {
                    Text(event.formattedCreatedAt)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(viewModel.deviceName(for: event.deviceId))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(.secondarySystemBackground))
        )
    }
}
