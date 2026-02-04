import SwiftUI

struct EventsScreen: View {

    @EnvironmentObject var viewModel: EventsViewModel

    @State private var selectedDeviceId: String = "ALL"
    @State private var selectedType: String = "ALL"

    // MARK: - Фильтрованные события для списка

    private var filteredEvents: [Event] {
        viewModel.events.filter { event in
            let deviceMatches = (selectedDeviceId == "ALL" || event.deviceId == selectedDeviceId)
            let typeMatches = (selectedType == "ALL" || event.eventType == selectedType)
            return deviceMatches && typeMatches
        }
    }

    // Доступные устройства (из ViewModel)
    private var availableDeviceIds: [String] {
        viewModel.allDeviceIds
    }

    // Доступные типы событий (по фактическим данным)
    private var availableTypes: [String] {
        Array(Set(viewModel.events.map { $0.eventType })).sorted()
    }

    private func displayTitle(forType type: String) -> String {
        switch type {
        case "daily_claim": return "Ежедневный бонус"
        case "purchase": return "Покупка"
        case "debug_app_start": return "Запуск приложения"
        default: return type
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {

                // 🔎 Блок фильтров
                VStack(alignment: .leading, spacing: 8) {
                    Text("Фильтры")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack(spacing: 12) {
                        // Фильтр по устройству
                        VStack(alignment: .leading, spacing: 4) {

                            Picker("", selection: $selectedDeviceId) {
                                Text("Все устройства").tag("ALL")
                                ForEach(availableDeviceIds, id: \.self) { id in
                                    Text(viewModel.deviceName(for: id))
                                        .tag(id)
                                }
                            }
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        // Фильтр по типу события
                        VStack(alignment: .leading, spacing: 4) {

                            Picker("", selection: $selectedType) {
                                Text("Любой тип").tag("ALL")
                                ForEach(availableTypes, id: \.self) { type in
                                    Text(displayTitle(forType: type))
                                        .tag(type)
                                }
                            }
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(UIColor.secondarySystemBackground))

                // 📝 Содержимое
                if viewModel.isLoading {
                    ProgressView("Загружаем события...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = viewModel.errorMessage {
                    VStack(spacing: 8) {
                        Text("Ошибка")
                            .font(.headline)
                        Text(error)
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .foregroundColor(.red)
                        Button("Повторить") {
                            Task {
                                await viewModel.loadEvents()
                            }
                        }
                        .padding(.top, 8)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filteredEvents.isEmpty {
                    Text("Нет событий под выбранные фильтры 🫠")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(filteredEvents) { event in
                            EventRow(event: event)
                                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(Color(UIColor.systemBackground))
                }
            }
            .navigationTitle("События")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task {
                            await viewModel.loadEvents()
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }
}

// MARK: - Одна карточка события в списке

struct EventRow: View {
    @EnvironmentObject var viewModel: EventsViewModel
    let event: Event

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.secondarySystemBackground))

            HStack(alignment: .top, spacing: 12) {
                // Иконка типа события
                Text(event.friendlyIcon)
                    .font(.title)

                VStack(alignment: .leading, spacing: 6) {
                    // Заголовок
                    Text(event.friendlyTitle)
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    // Описание (если есть)
                    if let desc = event.friendlyDescription {
                        Text(desc)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Нижняя строка: дата + устройство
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

                Spacer(minLength: 0)
            }
            .padding(12)
        }
    }
}
