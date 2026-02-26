import SwiftUI

struct PairGenderSelectionScreen: View {
    @EnvironmentObject var pairSession: PairSession
    @Environment(\.colorScheme) var colorScheme
    @State private var selectedGender: String? = nil
    @State private var showAnimation = false
    @State private var shouldProceed = false
    @State private var showLogin = false
    
    var body: some View {
        ZStack {
            // Фон с градиентом - адаптивный к тёмной/светлой теме
            LinearGradient(
                gradient: Gradient(colors: colorScheme == .dark ? [
                    Color(red: 0.12, green: 0.08, blue: 0.14),
                    Color(red: 0.10, green: 0.08, blue: 0.16)
                ] : [
                    Color(red: 1.0, green: 0.95, blue: 0.98),
                    Color(red: 0.95, green: 0.90, blue: 0.99)
                ]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            VStack(spacing: 0) {
                // Верхняя часть - приветствие и анимация
                VStack(spacing: 20) {
                    // Анимированный заголовок
                    VStack(spacing: 12) {
                        Text("Добро пожаловать!")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(.primary)
                            .opacity(showAnimation ? 1 : 0)
                            .offset(y: showAnimation ? 0 : -20)
                        
                        Text("Давай начнём с выбора пола")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.secondary)
                            .opacity(showAnimation ? 1 : 0)
                            .offset(y: showAnimation ? 0 : -20)
                    }
                    .animation(.easeOut(duration: 0.6), value: showAnimation)
                    
                    // Декоративные сердечки с анимацией
                    HStack(spacing: 30) {
                        ForEach(0..<3, id: \.self) { index in
                            Image(systemName: "heart.fill")
                                .font(.system(size: 20))
                                .foregroundColor(.pink)
                                .opacity(showAnimation ? 1 : 0)
                                .scaleEffect(showAnimation ? 1 : 0.5)
                                .animation(
                                    .spring(response: 0.6, dampingFraction: 0.7)
                                        .delay(Double(index) * 0.15),
                                    value: showAnimation
                                )
                        }
                    }
                    .padding(.top, 10)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                
                Spacer()
                
                // Нижняя часть - выбор пола
                VStack(spacing: 20) {
                    Text("Выбери свой пол")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.primary)
                    
                    HStack(spacing: 20) {
                        // Кнопка для парней
                        GenderButton(
                            icon: "person.fill",
                            label: "Парень",
                            isSelected: selectedGender == "boy",
                            color: Color(red: 0.2, green: 0.5, blue: 1.0)
                        ) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                selectedGender = "boy"
                            }
                        }
                        
                        // Кнопка для девушек
                        GenderButton(
                            icon: "heart.fill",
                            label: "Девушка",
                            isSelected: selectedGender == "girl",
                            color: Color(red: 1.0, green: 0.2, blue: 0.6)
                        ) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                selectedGender = "girl"
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    
                    // Кнопка продолжения
                    if selectedGender != nil {
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                pairSession.selectedGender = selectedGender ?? "boy"
                            }
                        }) {
                            HStack(spacing: 8) {
                                Text("Продолжить")
                                    .font(.system(size: 16, weight: .semibold))
                                
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .foregroundColor(.white)
                            .background(
                                LinearGradient(
                                    gradient: Gradient(colors: [
                                        selectedGender == "boy" ? Color(red: 0.2, green: 0.5, blue: 1.0) : Color(red: 1.0, green: 0.2, blue: 0.6),
                                        selectedGender == "boy" ? Color(red: 0.1, green: 0.4, blue: 0.9) : Color(red: 0.9, green: 0.1, blue: 0.5)
                                    ]),
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .cornerRadius(14)
                            .shadow(color: (selectedGender == "boy" ? Color(red: 0.2, green: 0.5, blue: 1.0) : Color(red: 1.0, green: 0.2, blue: 0.6)).opacity(0.3), radius: 8, x: 0, y: 4)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                        .transition(.opacity.combined(with: .scale))
                    }
                    
                    // Информационный текст
                    Text("Это поможет нам лучше адаптировать приложение под тебя")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                        .padding(.top, 8)

                    // Кнопка входа в существующий аккаунт
                    Button {
                        showLogin = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "person.crop.circle.badge.checkmark")
                                .font(.system(size: 14))
                            Text("У меня уже есть аккаунт")
                                .font(.system(size: 14, weight: .medium))
                        }
                        .foregroundColor(.secondary)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 20)
                        .background(
                            Capsule()
                                .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                        )
                    }
                    .padding(.top, 4)
                    .sheet(isPresented: $showLogin) {
                        LoginAccountSheet()
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            }
            .padding(.horizontal, 20)
        }
        .onAppear {
            showAnimation = true
        }
        .navigationBarHidden(true)
    }
}

// MARK: - GenderButton Component

struct GenderButton: View {
    let icon: String
    let label: String
    let isSelected: Bool
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundColor(.white)
                
                Text(label)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 140)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(color)
                    .shadow(color: color.opacity(0.4), radius: 8, x: 0, y: 4)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(
                        isSelected ? Color.white : Color.clear,
                        lineWidth: isSelected ? 3 : 0
                    )
                    .shadow(color: isSelected ? color.opacity(0.6) : Color.clear, radius: 12, x: 0, y: 0)
            )
            .scaleEffect(isSelected ? 1.05 : 1.0)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

#Preview {
    PairGenderSelectionScreen()
}
