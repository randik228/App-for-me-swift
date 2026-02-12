//
//  CommandsViewModel.swift
//  App for me
//
//  Created by Alex on 06.12.2025.
//

import SwiftUI
import Combine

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

    func sendAdjustHearts(to deviceId: String, delta: Int) async {
        // 0 – нет смысла отправлять команду
        guard delta != 0 else { return }

        let description: String
        if delta > 0 {
            description = "Подарено \(delta) ❤️ (команда в БД)"
        } else {
            description = "Отнято \(abs(delta)) ❤️ (команда в БД)"
        }

        await sendCommand(
            type: "adjust_hearts",          // новый тип команды
            to: deviceId,
            payload: [
                "delta": "\(delta)"        // может быть и +, и -
            ],
            humanDescription: description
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
    @State private var heartsDelta: Int = 1

    private var availableDeviceIds: [String] {
        let ids = eventsViewModel.events.map { $0.deviceId }
        return Array(Set(ids)).sorted()
    }

    private func deviceName(for id: String) -> String {
        if let friendly = eventsViewModel.deviceNames[id] {
            return friendly
        }
        return id
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemBackground).ignoresSafeArea()
                
                VStack(spacing: 0) {
                    // Header
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Команды")
                            .font(.title2)
                            .fontWeight(.bold)
                        
                        Text("Отправляй команды на Android-приложение")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(.systemBackground))

                    // Если нет ни одного device_id
                    if availableDeviceIds.isEmpty {
                        VStack(spacing: 16) {
                            Image(systemName: "iphone.gen2.slash")
                                .font(.system(size: 48))
                                .foregroundColor(.secondary)
                            
                            Text("Нет подключенных устройств")
                                .font(.headline)
                            
                            Text("Пусть её приложение отправит хоть одно событие ❤️")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(24)
                    } else {
                        ScrollView {
                            VStack(spacing: 16) {
                                // Выбор устройства
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "smartphone")
                                            .font(.system(size: 12))
                                            .foregroundColor(.accentColor)
                                        
                                        Text("Выбранное устройство")
                                            .font(.caption)
                                            .fontWeight(.semibold)
                                            .foregroundColor(.secondary)
                                    }
                                    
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
                                    .pickerStyle(.segmented)
                                }
                                .padding(12)
                                .background(Color(.secondarySystemBackground))
                                .cornerRadius(12)

                                // Карточка: импульс любви
                                CommandCardNew(
                                    icon: "heart.fill",
                                    iconColor: .pink,
                                    title: "Импульс любви",
                                    subtitle: "Отправить сигнал любви",
                                    isLoading: viewModel.isSending
                                ) {
                                    if let dev = selectedDeviceId ?? availableDeviceIds.first {
                                        Task {
                                            await viewModel.sendLovePulse(to: dev)
                                        }
                                    }
                                }

                                // Карточка: подарить сердечки
                                CommandCardNew(
                                    icon: "gift.fill",
                                    iconColor: .orange,
                                    title: "Баланс сердечек",
                                    subtitle: "Изменить количество ❤️",
                                    isLoading: viewModel.isSending
                                ) {
                                    if let dev = selectedDeviceId ?? availableDeviceIds.first,
                                       heartsDelta != 0 {
                                        Task {
                                            await viewModel.sendAdjustHearts(to: dev, delta: heartsDelta)
                                        }
                                    }
                                } extraContent: {
                                    VStack(spacing: 12) {
                                        HStack(spacing: 12) {
                                            Button(action: { heartsDelta -= 1 }) {
                                                Image(systemName: "minus.circle.fill")
                                                    .font(.system(size: 20))
                                                    .foregroundColor(.red)
                                            }
                                            
                                            Spacer()
                                            
                                            VStack(spacing: 2) {
                                                Text(heartsDelta >= 0 ? "Подарить" : "Отнять")
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                                
                                                Text(heartsDelta >= 0 ? "+\(heartsDelta)" : "\(heartsDelta)")
                                                    .font(.headline)
                                                    .foregroundColor(heartsDelta > 0 ? .green : heartsDelta < 0 ? .red : .secondary)
                                            }
                                            
                                            Spacer()
                                            
                                            Button(action: { heartsDelta += 1 }) {
                                                Image(systemName: "plus.circle.fill")
                                                    .font(.system(size: 20))
                                                    .foregroundColor(.green)
                                            }
                                        }
                                        .padding(.horizontal, 4)
                                    }
                                }

                                // Карточка: кастомное напоминание
                                CommandCardNew(
                                    icon: "bell.fill",
                                    iconColor: .blue,
                                    title: "Напоминание",
                                    subtitle: "Отправить сообщение",
                                    isLoading: viewModel.isSending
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
                                    TextField("Введи текст напоминания...",
                                              text: $customReminderText)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.footnote)
                                }
                            }
                            .padding(16)
                        }

                        // Status messages
                        VStack(spacing: 8) {
                            if viewModel.isSending {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .scaleEffect(0.8)
                                    Text("Отправляем команду...")
                                        .font(.caption)
                                }
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 8)
                                .background(Color.blue.opacity(0.1))
                                .cornerRadius(8)
                            }

                            if let status = viewModel.lastStatus {
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.green)
                                    Text(status)
                                        .font(.caption)
                                        .foregroundColor(.green)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 12)
                                .background(Color.green.opacity(0.1))
                                .cornerRadius(8)
                            }

                            if let error = viewModel.errorMessage {
                                HStack(spacing: 8) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.red)
                                    Text(error)
                                        .font(.caption)
                                        .foregroundColor(.red)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 12)
                                .background(Color.red.opacity(0.1))
                                .cornerRadius(8)
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationBarHidden(true)
        }
    }
}

// MARK: - Новая красивая карточка команды

struct CommandCardNew<ExtraContent: View>: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    let isLoading: Bool
    let action: () -> Void
    var extraContent: () -> ExtraContent

    init(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        isLoading: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder extraContent: @escaping () -> ExtraContent = { EmptyView() }
    ) {
        self.icon = icon
        self.iconColor = iconColor
        self.title = title
        self.subtitle = subtitle
        self.isLoading = isLoading
        self.action = action
        self.extraContent = extraContent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(iconColor.opacity(0.1))
                    
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(iconColor)
                }
                .frame(width: 44, height: 44)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
            }

            extraContent()

            Button(action: action) {
                HStack(spacing: 8) {
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                    
                    Text("Отправить")
                        .fontWeight(.semibold)
                    
                    Spacer()
                    
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 12))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundColor(.white)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(iconColor)
                )
            }
            .disabled(isLoading)
        }
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(14)
    }
}

// MARK: - Старая карточка (оставляем для совместимости)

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
