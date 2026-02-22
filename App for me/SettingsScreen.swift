//
//  SettingsScreen.swift
//  App for me
//
//  Created by Alex on 03.12.2025.
//


import SwiftUI
import UserNotifications

struct SettingsScreen: View {

    @EnvironmentObject var viewModel: EventsViewModel
    @EnvironmentObject var themeManager: ThemeManager
    @State private var localNames: [String: String] = [:]

    var body: some View {
        NavigationView {
            Form {

                Section(header: Text("Отслеживаемое устройство")) {
                    if viewModel.allDeviceIds.isEmpty {
                        Text("Пока нет устройств.\nОткрой приложение на её телефоне, чтобы появились события.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else {
                        Picker("Устройство", selection: trackedDeviceBinding) {
                            ForEach(viewModel.allDeviceIds, id: \.self) { id in
                                Text(viewModel.deviceName(for: id))
                                    .tag(id)
                            }
                        }
                    }
                }

                Section(header: Text("Имена устройств")) {
                    if viewModel.allDeviceIds.isEmpty {
                        Text("Устройства появятся автоматически, как только в Supabase будут события.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(viewModel.allDeviceIds, id: \.self) { id in
                            HStack {
                                TextField("Имя устройства", text: nameBinding(for: id))
                                Text(id)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                
                Section(footer: Text("Имя и отслеживаемое устройство используются на главном экране сводки.")) {
                    if let trackedId = viewModel.trackedDeviceId {
                        Text("Сейчас отслеживается: \(viewModel.deviceName(for: trackedId))")
                            .font(.subheadline)
                    } else {
                        Text("Отслеживаемое устройство не выбрано — сводка показывает все события.")
                            .font(.subheadline)
                    }
                }
            }

            Section(header: Text("Оформление")) {
                ForEach(AppTheme.allCases, id: \.rawValue) { theme in
                    Button {
                        themeManager.current = theme
                    } label: {
                        HStack {
                            Label(theme.title, systemImage: theme.icon)
                                .foregroundColor(.primary)
                            Spacer()
                            if themeManager.current == theme {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.blue)
                                    .fontWeight(.semibold)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Настройки")
            .onAppear {
                var initial: [String: String] = [:]
                for id in viewModel.allDeviceIds {
                    initial[id] = viewModel.deviceName(for: id)
                }
                localNames = initial
            }
        }
    }

    // MARK: - Bindings

    private var trackedDeviceBinding: Binding<String> {
        Binding<String>(
            get: {
                if let id = viewModel.trackedDeviceId,
                   viewModel.allDeviceIds.contains(id) {
                    return id
                } else {
                    // если ещё ничего не выбрано — берём первое устройство
                    return viewModel.allDeviceIds.first ?? ""
                }
            },
            set: { newValue in
                viewModel.trackedDeviceId = newValue
            }
        )
    }

    private func nameBinding(for id: String) -> Binding<String> {
        Binding<String>(
            get: {
                localNames[id] ?? viewModel.deviceName(for: id)
            },
            set: { newValue in
                localNames[id] = newValue
                viewModel.setDeviceName(newValue, for: id)
            }
        )
    }
}
