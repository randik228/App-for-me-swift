import SwiftUI

// MARK: - RegisterAccountSheet

struct RegisterAccountSheet: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var auth = AuthManager.shared

    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var alertIsSuccess = false
    @FocusState private var focusField: Field?

    enum Field { case email, password, confirm }

    private var isFormValid: Bool {
        !email.trimmingCharacters(in: .whitespaces).isEmpty &&
        password.count >= 6 &&
        password == confirmPassword
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 28) {

                    // Иконка
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(LinearGradient(
                                    colors: [.blue.opacity(0.15), .purple.opacity(0.15)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing
                                ))
                                .frame(width: 80, height: 80)
                            Image(systemName: "person.badge.plus")
                                .font(.system(size: 34, weight: .medium))
                                .foregroundStyle(
                                    LinearGradient(colors: [.blue, .purple],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                                )
                        }
                        Text("Создать аккаунт")
                            .font(.title2.bold())
                        Text("Привяжи email и пароль,\nчтобы войти с любого устройства")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)

                    // Поля
                    VStack(spacing: 14) {
                        AuthTextField(
                            icon: "envelope.fill",
                            placeholder: "Email",
                            text: $email,
                            keyboard: .emailAddress,
                            contentType: .emailAddress,
                            isSecure: false
                        )
                        .focused($focusField, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focusField = .password }

                        AuthTextField(
                            icon: "lock.fill",
                            placeholder: "Пароль (минимум 6 символов)",
                            text: $password,
                            keyboard: .default,
                            contentType: .newPassword,
                            isSecure: true
                        )
                        .focused($focusField, equals: .password)
                        .submitLabel(.next)
                        .onSubmit { focusField = .confirm }

                        AuthTextField(
                            icon: "lock.rotation",
                            placeholder: "Повтор пароля",
                            text: $confirmPassword,
                            keyboard: .default,
                            contentType: .newPassword,
                            isSecure: true
                        )
                        .focused($focusField, equals: .confirm)
                        .submitLabel(.done)
                        .onSubmit { Task { await submit() } }

                        if !confirmPassword.isEmpty && password != confirmPassword {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .font(.caption)
                                Text("Пароли не совпадают")
                                    .font(.caption)
                            }
                            .foregroundColor(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                        }
                    }

                    // Кнопка
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 10) {
                            if auth.isLoading {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                            }
                            Text("Создать и привязать")
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(
                            LinearGradient(colors: [.blue, .purple],
                                           startPoint: .leading, endPoint: .trailing)
                            .opacity(isFormValid ? 1 : 0.4)
                        )
                        .cornerRadius(14)
                    }
                    .disabled(!isFormValid || auth.isLoading)

                    Spacer(minLength: 20)
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
            }
            .navigationTitle("Привязать аккаунт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Отмена") { dismiss() }
                }
            }
        }
        .alert(alertIsSuccess ? "Готово ✅" : "Ошибка", isPresented: $showAlert) {
            Button("OK") { if alertIsSuccess { dismiss() } }
        } message: {
            Text(alertMessage)
        }
    }

    private func submit() async {
        focusField = nil
        do {
            try await auth.signUpAndLink(
                email: email.trimmingCharacters(in: .whitespaces),
                password: password
            )
            alertMessage = "Аккаунт создан и привязан к устройству!"
            alertIsSuccess = true
            showAlert = true
        } catch {
            alertMessage = error.localizedDescription
            alertIsSuccess = false
            showAlert = true
        }
    }
}

// MARK: - LoginAccountSheet

struct LoginAccountSheet: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var auth = AuthManager.shared

    @State private var email = ""
    @State private var password = ""
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var alertIsSuccess = false
    @State private var showForgotPassword = false
    @State private var resetEmail = ""
    @State private var showResetAlert = false
    @State private var resetAlertMessage = ""
    @FocusState private var focusField: Field?

    enum Field { case email, password }

    private var isFormValid: Bool {
        !email.trimmingCharacters(in: .whitespaces).isEmpty && password.count >= 6
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 28) {

                    // Иконка
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(LinearGradient(
                                    colors: [.green.opacity(0.15), .blue.opacity(0.15)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing
                                ))
                                .frame(width: 80, height: 80)
                            Image(systemName: "person.fill.checkmark")
                                .font(.system(size: 34, weight: .medium))
                                .foregroundStyle(
                                    LinearGradient(colors: [.green, .blue],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                                )
                        }
                        Text("Войти в аккаунт")
                            .font(.title2.bold())
                        Text("Войди, чтобы синхронизировать\nданные с другими устройствами")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)

                    // Поля
                    VStack(spacing: 14) {
                        AuthTextField(
                            icon: "envelope.fill",
                            placeholder: "Email",
                            text: $email,
                            keyboard: .emailAddress,
                            contentType: .emailAddress,
                            isSecure: false
                        )
                        .focused($focusField, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focusField = .password }

                        AuthTextField(
                            icon: "lock.fill",
                            placeholder: "Пароль",
                            text: $password,
                            keyboard: .default,
                            contentType: .password,
                            isSecure: true
                        )
                        .focused($focusField, equals: .password)
                        .submitLabel(.done)
                        .onSubmit { Task { await submit() } }
                    }

                    // Кнопка "Войти"
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 10) {
                            if auth.isLoading {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "arrow.right.circle.fill")
                            }
                            Text("Войти")
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(
                            LinearGradient(colors: [.green, .blue],
                                           startPoint: .leading, endPoint: .trailing)
                            .opacity(isFormValid ? 1 : 0.4)
                        )
                        .cornerRadius(14)
                    }
                    .disabled(!isFormValid || auth.isLoading)

                    // Ссылка "Забыли пароль?"
                    Button {
                        resetEmail = email
                        showForgotPassword = true
                    } label: {
                        Text("Забыли пароль?")
                            .font(.subheadline)
                            .foregroundColor(.blue)
                            .underline()
                    }

                    Spacer(minLength: 20)
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
            }
            .navigationTitle("Войти")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Отмена") { dismiss() }
                }
            }
        }
        .alert(alertIsSuccess ? "Готово ✅" : "Ошибка", isPresented: $showAlert) {
            Button("OK") { if alertIsSuccess { dismiss() } }
        } message: {
            Text(alertMessage)
        }
        // Диалог: "Данных для аккаунта не найдено — привязать текущие?"
        .alert("Данные не найдены", isPresented: $auth.showLinkCurrentDataDialog) {
            Button("Привязать") {
                Task { await auth.confirmLinkCurrentData() }
                dismiss()
            }
            Button("Отмена", role: .cancel) {
                auth.cancelLinkCurrentData()
                dismiss()
            }
        } message: {
            Text("Данных для этого аккаунта не найдено. Привязать текущие данные устройства к этому аккаунту?")
        }
        // Диалог: "Устройство привязано к другому аккаунту — конфликт"
        .alert("Конфликт аккаунтов", isPresented: $auth.showConflictDialog) {
            Button("Выйти из аккаунта", role: .destructive) {
                Task { await auth.signOut() }
                auth.showConflictDialog = false
                dismiss()
            }
            Button("Продолжить как гость", role: .cancel) {
                auth.showConflictDialog = false
                dismiss()
            }
        } message: {
            Text("Это устройство уже привязано к другому аккаунту. Войти в новый аккаунт или остаться в текущем?")
        }
        // Модалка "Забыли пароль?"
        .alert("Восстановление пароля", isPresented: $showForgotPassword) {
            TextField("Email", text: $resetEmail)
                .keyboardType(.emailAddress)
                .autocapitalization(.none)
            Button("Отправить письмо") {
                Task { await sendReset() }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Введи email — мы отправим ссылку для восстановления пароля")
        }
        .alert(resetAlertMessage.contains("✅") ? "Готово" : "Ошибка",
               isPresented: $showResetAlert) {
            Button("OK") {}
        } message: {
            Text(resetAlertMessage)
        }
    }

    private func submit() async {
        focusField = nil
        do {
            try await auth.signIn(
                email: email.trimmingCharacters(in: .whitespaces),
                password: password
            )
            alertMessage = "Вход выполнен! Данные синхронизированы."
            alertIsSuccess = true
            showAlert = true
        } catch {
            alertMessage = error.localizedDescription
            alertIsSuccess = false
            showAlert = true
        }
    }

    private func sendReset() async {
        let trimmed = resetEmail.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            resetAlertMessage = "Введи email для восстановления"
            showResetAlert = true
            return
        }
        do {
            try await auth.resetPassword(email: trimmed)
            resetAlertMessage = "✅ Письмо отправлено на \(trimmed). Проверь почту."
        } catch {
            resetAlertMessage = error.localizedDescription
        }
        showResetAlert = true
    }
}

// MARK: - AuthTextField (переиспользуемый компонент)

struct AuthTextField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    let keyboard: UIKeyboardType
    let contentType: UITextContentType
    let isSecure: Bool

    @State private var isPasswordVisible = false
    @Environment(\.colorScheme) var colorScheme

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.secondary)
                .frame(width: 20)

            if isSecure && !isPasswordVisible {
                SecureField(placeholder, text: $text)
                    .textContentType(contentType)
                    .keyboardType(keyboard)
                    .autocapitalization(.none)
                    .autocorrectionDisabled()
            } else {
                TextField(placeholder, text: $text)
                    .textContentType(contentType)
                    .keyboardType(keyboard)
                    .autocapitalization(.none)
                    .autocorrectionDisabled()
            }

            if isSecure {
                Button {
                    isPasswordVisible.toggle()
                } label: {
                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(colorScheme == .dark ? Color(.systemGray6) : Color(.systemBackground))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(.systemGray4), lineWidth: 1)
        )
    }
}
