import SwiftUI

struct ResetPasswordScreen: View {
    @ObservedObject private var auth = AuthManager.shared

    var onDone: (() -> Void)? = nil

    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var alertIsSuccess = false
    @State private var didSucceed = false
    @FocusState private var focusField: Field?

    enum Field { case password, confirm }

    private var isFormValid: Bool {
        newPassword.count >= 6 && newPassword == confirmPassword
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
                                    colors: [.orange.opacity(0.15), .red.opacity(0.15)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing
                                ))
                                .frame(width: 80, height: 80)
                            Image(systemName: "lock.rotation.open")
                                .font(.system(size: 34, weight: .medium))
                                .foregroundStyle(
                                    LinearGradient(colors: [.orange, .red],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                                )
                        }
                        Text("Новый пароль")
                            .font(.title2.bold())
                        Text("Введи новый пароль\nдля своего аккаунта")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 20)

                    // Поля
                    VStack(spacing: 14) {
                        AuthTextField(
                            icon: "lock.fill",
                            placeholder: "Новый пароль (минимум 6 символов)",
                            text: $newPassword,
                            keyboard: .default,
                            contentType: .newPassword,
                            isSecure: true
                        )
                        .focused($focusField, equals: .password)
                        .submitLabel(.next)
                        .onSubmit { focusField = .confirm }

                        AuthTextField(
                            icon: "lock.rotation",
                            placeholder: "Повтор нового пароля",
                            text: $confirmPassword,
                            keyboard: .default,
                            contentType: .newPassword,
                            isSecure: true
                        )
                        .focused($focusField, equals: .confirm)
                        .submitLabel(.done)
                        .onSubmit { Task { await submit() } }

                        if !confirmPassword.isEmpty && newPassword != confirmPassword {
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
                                Image(systemName: "checkmark.shield.fill")
                            }
                            Text("Сохранить пароль")
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(
                            LinearGradient(colors: [.orange, .red],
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
            .navigationTitle("Установить пароль")
            .navigationBarTitleDisplayMode(.inline)
            // Кнопка "Отмена" только если ещё не успешно сохранили
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if !didSucceed {
                        Button("Отмена") {
                            onDone?()
                        }
                    }
                }
            }
            .interactiveDismissDisabled(!didSucceed)
        }
        .alert(alertIsSuccess ? "Готово ✅" : "Ошибка", isPresented: $showAlert) {
            Button("OK") {
                if alertIsSuccess {
                    onDone?()
                }
            }
        } message: {
            Text(alertMessage)
        }
    }

    private func submit() async {
        focusField = nil
        do {
            try await auth.updatePassword(newPassword: newPassword)
            didSucceed = true
            alertMessage = "Пароль успешно изменён!"
            alertIsSuccess = true
            showAlert = true
        } catch {
            alertMessage = error.localizedDescription
            alertIsSuccess = false
            showAlert = true
        }
    }
}
