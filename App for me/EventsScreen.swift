import SwiftUI

struct EventsScreen: View {

    @EnvironmentObject var viewModel: EventsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDeviceId: String = "ALL"
    @State private var selectedType: String = "ALL"

    private var filteredEvents: [Event] {
        viewModel.events.filter { event in
            let deviceMatches = (selectedDeviceId == "ALL" || event.deviceId == selectedDeviceId)
            let typeMatches = (selectedType == "ALL" || event.eventType == selectedType)
            return deviceMatches && typeMatches
        }
    }

    private var availableDeviceIds: [String] { viewModel.allDeviceIds }

    private var availableTypes: [String] {
        Array(Set(viewModel.events.map { $0.eventType })).sorted()
    }

    private func displayTitle(forType type: String) -> String {
        switch type {
        case "daily_claim":         return "Ежедневный бонус"
        case "purchase":            return "Покупка"
        case "debug_app_start":     return "Запуск приложения"
        case "weekly_bonus":        return "Недельный бонус"
        case "task_completed":      return "Задание выполнено"
        case "task_accepted":       return "Задание принято"
        case "task_rejected":       return "Задание отклонено"
        case "task_submitted":      return "Задание на проверке"
        case "reward_sent":         return "Награда отправлена"
        case "reward_received":     return "Награда получена"
        case "pair_created":        return "Пара создана"
        case "pair_connected":      return "Пара подключена"
        case "achievement_unlocked": return "Достижение открыто"
        case "command_sent":        return "Команда отправлена"
        case "command_received":    return "Команда получена"
        case "balance_updated":     return "Баланс обновлён"
        case "streak_reset":        return "Серия сброшена"
        default:
            // Превращаем snake_case в читаемый текст
            return type
                .replacingOccurrences(of: "_", with: " ")
                .capitalized
        }
    }

    // Группировка событий по дате
    private var groupedEvents: [(String, [Event])] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM yyyy"

        var groups: [(String, [Event])] = []
        var seen: [String: Int] = [:]

        for event in filteredEvents {
            let key: String
            if let date = parseDate(event.createdAt) {
                if Calendar.current.isDateInToday(date) {
                    key = "Сегодня"
                } else if Calendar.current.isDateInYesterday(date) {
                    key = "Вчера"
                } else {
                    key = formatter.string(from: date)
                }
            } else {
                key = "Неизвестно"
            }
            if let idx = seen[key] {
                groups[idx].1.append(event)
            } else {
                seen[key] = groups.count
                groups.append((key, [event]))
            }
        }
        return groups
    }

    private func parseDate(_ str: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: str) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: str)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {

                // MARK: Заголовок
                HStack(alignment: .center) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.primary)
                            .frame(width: 36, height: 36)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(Circle())
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("События")
                            .font(.title2.bold())
                        Text("\(filteredEvents.count) записей")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.leading, 8)

                    Spacer()

                    Button {
                        Task { await viewModel.loadEvents() }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color(.secondarySystemBackground))
                                .frame(width: 36, height: 36)
                            if viewModel.isLoading {
                                ProgressView().frame(width: 18, height: 18)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(.primary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(.systemGroupedBackground))

                // MARK: Фильтры
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // Фильтр устройства
                        Menu {
                            Button("Все устройства") { selectedDeviceId = "ALL" }
                            ForEach(availableDeviceIds, id: \.self) { id in
                                Button(viewModel.deviceName(for: id)) { selectedDeviceId = id }
                            }
                        } label: {
                            FilterChip(
                                title: selectedDeviceId == "ALL"
                                    ? "Все устройства"
                                    : viewModel.deviceName(for: selectedDeviceId),
                                icon: "iphone",
                                isActive: selectedDeviceId != "ALL"
                            )
                        }

                        // Фильтр типа
                        Menu {
                            Button("Любой тип") { selectedType = "ALL" }
                            ForEach(availableTypes, id: \.self) { type in
                                Button(displayTitle(forType: type)) { selectedType = type }
                            }
                        } label: {
                            FilterChip(
                                title: selectedType == "ALL"
                                    ? "Любой тип"
                                    : displayTitle(forType: selectedType),
                                icon: "line.3.horizontal.decrease",
                                isActive: selectedType != "ALL"
                            )
                        }

                        // Сброс фильтров
                        if selectedDeviceId != "ALL" || selectedType != "ALL" {
                            Button {
                                selectedDeviceId = "ALL"
                                selectedType = "ALL"
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "xmark")
                                        .font(.caption.bold())
                                    Text("Сбросить")
                                        .font(.caption.weight(.medium))
                                }
                                .foregroundColor(.red)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.red.opacity(0.1))
                                .cornerRadius(20)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .background(Color(.systemGroupedBackground))

                Divider()

                // MARK: Содержимое
                if viewModel.isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Загружаем события...")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))

                } else if let error = viewModel.errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 36))
                            .foregroundColor(.orange)
                        Text("Ошибка загрузки")
                            .font(.headline)
                        Text(error)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Повторить") {
                            Task { await viewModel.loadEvents() }
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 4)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))

                } else if filteredEvents.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "tray")
                            .font(.system(size: 40))
                            .foregroundColor(.secondary.opacity(0.5))
                        Text("Нет событий")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Text("Попробуй изменить фильтры")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))

                } else {
                    ScrollView {
                        LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                            ForEach(groupedEvents, id: \.0) { date, events in
                                Section {
                                    VStack(spacing: 8) {
                                        ForEach(events) { event in
                                            EventRow(event: event)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.bottom, 16)
                                } header: {
                                    HStack {
                                        Text(date)
                                            .font(.footnote.weight(.semibold))
                                            .foregroundColor(.secondary)
                                        Spacer()
                                        Text("\(events.count) событий")
                                            .font(.caption2)
                                            .foregroundColor(.secondary.opacity(0.7))
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(Color(.systemGroupedBackground))
                                }
                            }
                        }
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                    .background(Color(.systemGroupedBackground))
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationBarHidden(true)
        }
    }
}

// MARK: - FilterChip

private struct FilterChip: View {
    let title: String
    let icon: String
    let isActive: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.bold())
            Text(title)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
        }
        .foregroundColor(isActive ? .white : .primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isActive ? Color.blue : Color(.secondarySystemBackground))
        .cornerRadius(20)
    }
}

// MARK: - EventRow

struct EventRow: View {
    @EnvironmentObject var viewModel: EventsViewModel
    let event: Event

    private var tint: Color {
        switch event.eventType {
        case "daily_claim":    return .pink
        case "purchase":       return .orange
        case "debug_app_start": return .blue
        default:               return .purple
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Иконка
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(tint.opacity(0.12))
                    .frame(width: 44, height: 44)
                Text(event.friendlyIcon)
                    .font(.title3)
            }

            // Контент
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(event.friendlyTitle)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(event.formattedCreatedAt)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                if let desc = event.friendlyDescription {
                    Text(desc)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(viewModel.deviceName(for: event.deviceId))
                    .font(.caption2)
                    .foregroundColor(.secondary.opacity(0.7))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(.tertiarySystemBackground))
                    .cornerRadius(6)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
        .shadow(color: tint.opacity(0.06), radius: 4, x: 0, y: 2)
    }
}
