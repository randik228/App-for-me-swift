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
    @EnvironmentObject var pairState: PairStateManager
    @EnvironmentObject var pairSession: PairSession
    @ObservedObject private var auth = AuthManager.shared
    @State private var localNames: [String: String] = [:]
    @State private var showProfile = false
    @State private var showCommands = false
    @State private var copiedCode = false
    @State private var showRegister = false
    @State private var showLogin = false
    @State private var showSignOutConfirm = false

    var body: some View {
        NavigationView {
            Form {
                // MARK: - Аккаунт
                Section(header: Text("Аккаунт")) {
                    HStack(spacing: 10) {
                        Image(systemName: auth.isLinked ? "person.crop.circle.fill.badge.checkmark" : "person.crop.circle.badge.questionmark")
                            .font(.system(size: 18))
                            .foregroundColor(auth.isLinked ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(auth.isLinked ? "Аккаунт привязан" : "Гость")
                                .font(.subheadline.weight(.semibold))
                            if let email = auth.linkedEmail, auth.isLinked {
                                Text(email)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                Text("Данные хранятся только на этом устройстве")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)

                    if !auth.isLinked {
                        Button { showRegister = true } label: {
                            Label("Привязать к аккаунту", systemImage: "person.badge.plus")
                                .foregroundColor(.blue)
                        }
                        Button { showLogin = true } label: {
                            Label("Войти в аккаунт", systemImage: "arrow.right.circle")
                                .foregroundColor(.primary)
                        }
                    } else {
                        Button(role: .destructive) {
                            showSignOutConfirm = true
                        } label: {
                            Label("Выйти из аккаунта", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
                }

                // MARK: - Профиль
                Section(header: Text("Профиль")) {
                    Button {
                        showProfile = true
                    } label: {
                        HStack {
                            Label("Мой профиль", systemImage: "person.circle")
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                // MARK: - Пара
                Section(header: Text("Пара")) {
                    if pairState.isPairActive {
                        HStack {
                            Label("Статус", systemImage: "heart.fill")
                            Spacer()
                            Text("Пара активна ✅")
                                .font(.subheadline)
                                .foregroundColor(.green)
                        }
                    } else {
                        HStack {
                            Label("Статус", systemImage: "hourglass")
                            Spacer()
                            Text("Ожидаем партнёра")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }

                        if let code = pairState.inviteCode ?? UserDefaults.standard.string(forKey: "pair_invite_code") {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Код приглашения")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                HStack {
                                    Text(code)
                                        .font(.system(.title3, design: .monospaced).bold())
                                        .foregroundColor(.blue)
                                    Spacer()
                                    Button {
                                        UIPasteboard.general.string = code
                                        withAnimation { copiedCode = true }
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                            withAnimation { copiedCode = false }
                                        }
                                    } label: {
                                        Label(copiedCode ? "Скопировано" : "Копировать",
                                              systemImage: copiedCode ? "checkmark" : "doc.on.doc")
                                            .font(.subheadline)
                                            .foregroundColor(copiedCode ? .green : .blue)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                // MARK: - Команды
                Section(header: Text("Команды")) {
                    Button {
                        showCommands = true
                    } label: {
                        HStack {
                            Label("Команды", systemImage: "bolt.heart.fill")
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                // MARK: - Оформление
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
            }
            .navigationTitle("Настройки")
            .sheet(isPresented: $showRegister) { RegisterAccountSheet() }
            .sheet(isPresented: $showLogin) { LoginAccountSheet() }
            .sheet(isPresented: $showProfile) {
                ProfileScreen().environmentObject(pairState)
            }
            .sheet(isPresented: $showCommands) {
                NavigationView {
                    CommandsScreen()
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("Закрыть") { showCommands = false }
                            }
                        }
                }
            }
            .confirmationDialog("Выйти из аккаунта?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) {
                    Task {
                        await auth.signOut()
                        pairSession.resetGenderAndPair()
                    }
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Данные пары останутся на устройстве, но для входа потребуется снова авторизоваться.")
            }
            .onAppear { }
        }
    }
}
