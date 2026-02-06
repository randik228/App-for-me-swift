import SwiftUI

struct AchievementsScreen: View {

    @EnvironmentObject var eventsViewModel: EventsViewModel

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Серия")) {
                    HStack {
                        Label("Текущая серия", systemImage: "flame.fill")
                            .foregroundColor(.orange)
                        Spacer()
                        if let streak = eventsViewModel.latestStreak {
                            Text("\(streak) дней")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        } else {
                            Text("нет данных")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section(header: Text("Сердечки")) {
                    HStack {
                        Label("Текущий баланс", systemImage: "heart.fill")
                            .foregroundColor(.pink)
                        Spacer()
                        if let balance = eventsViewModel.latestHeartsBalance {
                            Text("\(balance) ❤️")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        } else {
                            Text("нет данных")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    }
                    HStack {
                        Label("Ежедневные бонусы всего", systemImage: "gift.fill")
                            .foregroundColor(.pink)
                        Spacer()
                        Text("\(eventsViewModel.dailyClaimsCount)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Label("Покупок наград", systemImage: "cart.fill")
                            .foregroundColor(.orange)
                        Spacer()
                        Text("\(eventsViewModel.purchasesCount)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("Майлстоуны")) {
                    // Простые плейсхолдеры для будущих достижений
                    AchievementRow(title: "Первый подарок", achieved: eventsViewModel.purchasesCount > 0)
                    AchievementRow(title: "Серия 7 дней", achieved: (eventsViewModel.latestStreak ?? 0) >= 7)
                    AchievementRow(title: "100 сердечек на балансе", achieved: (eventsViewModel.latestHeartsBalance ?? 0) >= 100)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Достижения")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await eventsViewModel.loadEvents() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }
}

private struct AchievementRow: View {
    let title: String
    let achieved: Bool

    var body: some View {
        HStack {
            Image(systemName: achieved ? "rosette" : "rosette")
                .foregroundColor(achieved ? .green : .secondary)
            Text(title)
            Spacer()
            if achieved {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundColor(.green)
            } else {
                Text("в процессе")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}
