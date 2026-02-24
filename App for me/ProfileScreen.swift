import SwiftUI

// MARK: - ProfileScreen

struct ProfileScreen: View {
    @EnvironmentObject var pairState: PairStateManager
    @EnvironmentObject var pairSession: PairSession
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.dismiss) var dismiss
    @State private var showEditProfile = false

    private var isGirl: Bool { pairSession.selectedGender == "girl" }
    private var accentColor: Color {
        isGirl ? Color(red: 0.55, green: 0.35, blue: 1.0) : .blue
    }
    private var bgColor: Color {
        if isGirl {
            return colorScheme == .dark
                ? Color(red: 0.12, green: 0.08, blue: 0.18)
                : Color(red: 1.0, green: 0.94, blue: 0.97)
        }
        return Color(.systemGroupedBackground)
    }

    var body: some View {
        NavigationView {
            ZStack {
                bgColor.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 20) {
                        // Дата начала отношений
                        relationshipDateCard

                        // Карточка "Я"
                        ProfileCard(
                            title: "Я",
                            profile: pairState.myProfile,
                            isEditable: true,
                            accentColor: accentColor,
                            colorScheme: colorScheme,
                            isGirl: isGirl
                        ) { showEditProfile = true }

                        // Карточка "Партнёр"
                        ProfileCard(
                            title: isGirl ? "Парень" : "Девушка",
                            profile: pairState.partnerProfile,
                            isEditable: false,
                            accentColor: accentColor,
                            colorScheme: colorScheme,
                            isGirl: isGirl,
                            action: nil
                        )

                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                }
            }
            .navigationTitle("Профили")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.secondary)
                    }
                }
            }
            .sheet(isPresented: $showEditProfile) {
                EditProfileSheet()
                    .environmentObject(pairState)
                    .environmentObject(pairSession)
            }
            .task { await pairState.load() }
        }
    }

    // MARK: - Relationship Date Card

    private var relationshipDateCard: some View {
        VStack(spacing: 10) {
            HStack {
                Text("❤️ Вместе с")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
                Text("\(pairState.daysTogether) дн.")
                    .font(.subheadline.bold())
                    .foregroundColor(accentColor)
            }

            if let date = pairState.relationshipStartDate {
                let df: DateFormatter = {
                    let f = DateFormatter()
                    f.dateStyle = .long
                    f.locale = Locale(identifier: "ru_RU")
                    return f
                }()
                Text(df.string(from: date))
                    .font(.title3.bold())
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Дата не указана")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(16)
        .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
    }
}

// MARK: - ProfileCard

struct ProfileCard: View {
    let title: String
    let profile: UserProfileDTO?
    let isEditable: Bool
    let accentColor: Color
    let colorScheme: ColorScheme
    let isGirl: Bool
    let action: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Заголовок
            HStack {
                Text(title)
                    .font(.headline)
                    .foregroundColor(.primary)
                Spacer()
                if isEditable {
                    Button { action?() } label: {
                        Label("Редактировать", systemImage: "pencil")
                            .font(.subheadline)
                            .foregroundColor(accentColor)
                    }
                }
            }

            Divider()

            if let profile {
                // Аватар + имя
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(accentColor.opacity(0.15))
                            .frame(width: 60, height: 60)
                        Text(profile.displayName?.prefix(1).uppercased() ?? "?")
                            .font(.title.bold())
                            .foregroundColor(accentColor)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.displayName ?? "Имя не указано")
                            .font(.title3.bold())
                            .foregroundColor(.primary)
                        if let bd = profile.birthDate {
                            Text("🎂 \(formatBirthDate(bd))")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                // О себе
                if let about = profile.about, !about.isEmpty {
                    Text(about)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.gray.opacity(0.15))
                            .frame(width: 60, height: 60)
                        Image(systemName: "person.fill")
                            .font(.title)
                            .foregroundColor(.gray)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(isEditable ? "Заполни профиль" : "Профиль не заполнен")
                            .font(.title3.bold())
                            .foregroundColor(.primary)
                        Text(isEditable ? "Нажми \"Редактировать\"" : "Партнёр ещё не заполнил")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(16)
        .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
    }

    private func formatBirthDate(_ str: String) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        guard let date = df.date(from: str) else { return str }
        let out = DateFormatter()
        out.dateStyle = .long
        out.locale = Locale(identifier: "ru_RU")
        return out.string(from: date)
    }
}

// MARK: - EditProfileSheet

struct EditProfileSheet: View {
    @EnvironmentObject var pairState: PairStateManager
    @EnvironmentObject var pairSession: PairSession
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var colorScheme

    @State private var displayName: String = ""
    @State private var birthDate: Date = Date()
    @State private var hasBirthDate: Bool = false
    @State private var about: String = ""
    @State private var relationshipStartDate: Date = Date()
    @State private var hasRelationshipDate: Bool = false
    @State private var isSaving: Bool = false

    private var isGirl: Bool { pairSession.selectedGender == "girl" }
    private var accentColor: Color {
        isGirl ? Color(red: 0.55, green: 0.35, blue: 1.0) : .blue
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Личные данные")) {
                    TextField("Имя", text: $displayName)
                    Toggle("Указать дату рождения", isOn: $hasBirthDate)
                    if hasBirthDate {
                        DatePicker("Дата рождения", selection: $birthDate, displayedComponents: .date)
                    }
                }

                Section(header: Text("О себе")) {
                    TextEditor(text: $about)
                        .frame(minHeight: 80)
                }

                Section(header: Text("Дата начала отношений"), footer: Text("Это общее поле пары, видно обоим партнёрам")) {
                    Toggle("Указать дату", isOn: $hasRelationshipDate)
                    if hasRelationshipDate {
                        DatePicker("Когда начали встречаться", selection: $relationshipStartDate, displayedComponents: .date)
                    }
                }

                if let err = pairState.error {
                    Section {
                        Text("⚠️ \(err)")
                            .foregroundColor(.red)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle("Редактировать профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { save() }
                        .fontWeight(.semibold)
                        .foregroundColor(accentColor)
                        .disabled(isSaving)
                }
            }
            .onAppear { prefill() }
            .overlay {
                if isSaving {
                    Color.black.opacity(0.15).ignoresSafeArea()
                    ProgressView("Сохраняем…")
                        .padding(24)
                        .background(Color(.systemBackground))
                        .cornerRadius(16)
                }
            }
        }
    }

    private func prefill() {
        displayName = pairState.myProfile?.displayName ?? ""
        about       = pairState.myProfile?.about ?? ""

        if let bdStr = pairState.myProfile?.birthDate {
            let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
            df.locale = Locale(identifier: "en_US_POSIX")
            if let d = df.date(from: bdStr) { birthDate = d; hasBirthDate = true }
        }

        if let rd = pairState.relationshipStartDate {
            relationshipStartDate = rd; hasRelationshipDate = true
        }
    }

    private func save() {
        isSaving = true
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        let bdStr = hasBirthDate ? df.string(from: birthDate) : nil
        let rdDate = hasRelationshipDate ? relationshipStartDate : nil

        Task {
            await pairState.saveMyProfile(
                displayName: displayName.isEmpty ? nil : displayName,
                birthDate: bdStr,
                about: about.isEmpty ? nil : about,
                relationshipStartDate: rdDate
            )
            isSaving = false
            dismiss()
        }
    }
}

// MARK: - FillProfilePromptView

struct FillProfilePromptView: View {
    @EnvironmentObject var pairState: PairStateManager
    @EnvironmentObject var pairSession: PairSession

    private var isGirl: Bool { pairSession.selectedGender == "girl" }
    private var accentColor: Color {
        isGirl ? Color(red: 0.55, green: 0.35, blue: 1.0) : .blue
    }

    var body: some View {
        VStack(spacing: 24) {
            Text("🎉")
                .font(.system(size: 60))
            Text("Пара активирована!")
                .font(.title2.bold())
            Text("Хочешь заполнить профиль, чтобы партнёр мог видеть твою информацию?")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            VStack(spacing: 12) {
                Button {
                    pairState.dismissProfilePrompt(fillNow: true)
                } label: {
                    Text("Заполнить профиль")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(accentColor)
                        .cornerRadius(14)
                }

                Button {
                    pairState.dismissProfilePrompt(fillNow: false)
                } label: {
                    Text("Позже")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 32)
        }
        .padding(.vertical, 32)
    }
}
