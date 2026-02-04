import SwiftUI

// MARK: - ViewModel для отправки команд

@MainActor
final class CommandsViewModel: ObservableObject {
    @Published var isSending = false
    @Published var lastStatus: String?
    @Published var errorMessage: String?

    func sendLovePulse(to deviceId: String) async {
        await sendCommand(
            type: "love_pulse",
            to: deviceId,
            payload: [
                "message": "Разработчик очень тебя любит прямо сейчас 🥰"
            ],
            humanDescription: "Импульс любви отправлен"
        )
    }

    func sendManualHearts(to deviceId: String, hearts: Int) async {
        await sendCommand(
            type: "grant_hearts",
            to: deviceId,
            payload: [
                "hearts": "\(hearts)"
            ],
            humanDescription: "Подарено \(hearts) ❤️ (команда в БД)"
        )
    }

    func sendReminderText(to deviceId: String, text: String) async {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        await sendCommand(
            type: "show_reminder",
            to: deviceId,
            payload: [
                "text": text
            ],
            humanDescription: "Напоминание отправлено"
        )
    }

    private func sendCommand(
        type: String,
        to deviceId: String,
        payload: [String: String],
        humanDescription: String
    ) async {
        isSending = true
        errorMessage = nil
        lastStatus = nil

        do {
            try await SupabaseClient.shared.sendCommand(
                targetDeviceId: deviceId,
                commandType: type,
                payload: payload
            )
            lastStatus = humanDescription
        } catch {
            errorMessage = error.localizedDescription
        }

        isSending = false
    }
}

// MARK: - Экран команд

struct CommandsScreen: View {

    @EnvironmentObject var eventsViewModel: EventsViewModel
    @StateObject private var viewModel = CommandsViewModel()

    @State private var selectedDeviceId: String? = nil
    @State private var customReminderText: String = ""
    @State private var manualHearts: Int = 1

    private var availableDeviceIds: [String] {
        let ids = eventsViewModel.events.map { $0.deviceId }
        return Array(Set(ids)).sorted()
    }

    private func deviceName(for id: String) -> String {
        // Если в EventsViewModel уже есть метод deviceName(for:), можно использовать его
        if let fn = (eventsViewModel as AnyObject)
            .perform(NSSelectorFromString("deviceNameFor:"), with: id) {
            // не используем рефлексию, оставим простой вариант
        }
        // Если у тебя уже есть своя функция deviceName(for:) — смело замени эту реализацию

        // пока что просто показываем сам id
        return id
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {

                // Если нет ни одного device_id
                if availableDeviceIds.isEmpty {
                    Text("Пока нет данных об устройствах.\nСначала пусть её приложение отправит хоть одно событие ❤️")
                        .multilineTextAlignment(.center)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .padding()
                    Spacer()
                } else {
                    // Выбор устройства
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Устройство")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Picker("Устройство", selection: Binding(
                            get: {
                                selectedDeviceId ?? availableDeviceIds.first!
                            },
                            set: { newValue in
                                selectedDeviceId = newValue
                            }
                        )) {
                            ForEach(availableDeviceIds, id: \.self) { id in
                                Text(deviceName(for: id)).tag(id)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal)

                    ScrollView {
                        VStack(spacing: 16) {
                            // Карточка: импульс любви
                            CommandCard(
                                title: "Импульс любви",
                                subtitle: "Отправить ей сигнал любви 💞\n(потом Android-приложение проиграет анимацию)"
                            ) {
                                if let dev = selectedDeviceId ?? availableDeviceIds.first {
                                    Task {
                                        await viewModel.sendLovePulse(to: dev)
                                    }
                                }
                            }

                            // Карточка: подарить сердечки
                            CommandCard(
                                title: "Подарить сердечки",
                                subtitle: "Записать в БД команду на +N ❤️"
                            ) {
                                if let dev = selectedDeviceId ?? availableDeviceIds.first {
                                    Task {
                                        await viewModel.sendManualHearts(to: dev, hearts: manualHearts)
                                    }
                                }
                            } extraContent: {
                                Stepper(
                                    "Количество: \(manualHearts) ❤️",
                                    value: $manualHearts,
                                    in: 1...20
                                )
                            }

                            // Карточка: кастомное напоминание
                            CommandCard(
                                title: "Текстовое напоминание",
                                subtitle: "Твой кастомный текст, который потом отобразит Android-приложение"
                            ) {
                                if let dev = selectedDeviceId ?? availableDeviceIds.first {
                                    Task {
                                        await viewModel.sendReminderText(
                                            to: dev,
                                            text: customReminderText
                                        )
                                    }
                                }
                            } extraContent: {
                                TextField("Например: «Напиши мне когда освободишься»",
                                          text: $customReminderText)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 16)
                    }

                    if viewModel.isSending {
                        ProgressView("Отправляем команду...")
                            .padding(.bottom, 8)
                    }

                    if let status = viewModel.lastStatus {
                        Text(status)
                            .font(.footnote)
                            .foregroundColor(.green)
                            .padding(.bottom, 4)
                    }

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundColor(.red)
                            .padding(.bottom, 4)
                    }
                }
            }
            .navigationTitle("Команды")
        }
    }
}

// MARK: - Карточка команды

struct CommandCard<ExtraContent: View>: View {

    let title: String
    let subtitle: String
    let action: () -> Void
    var extraContent: () -> ExtraContent

    init(
        title: String,
        subtitle: String,
        action: @escaping () -> Void,
        @ViewBuilder extraContent: @escaping () -> ExtraContent = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.action = action
        self.extraContent = extraContent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)

            Text(subtitle)
                .font(.footnote)
                .foregroundColor(.secondary)

            extraContent()

            Button(action: action) {
                HStack {
                    Spacer()
                    Text("Отправить команду")
                        .fontWeight(.semibold)
                    Spacer()
                }
                .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(UIColor.secondarySystemBackground))
        )
    }
}