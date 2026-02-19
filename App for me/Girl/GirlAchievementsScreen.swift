import SwiftUI
import Combine

struct GirlAchievementsScreen: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var pairSession: PairSession

    private var deviceId: String {
        UserDefaults.standard.string(forKey: "deviceId") ?? ""
    }

    @StateObject private var vm: GirlAchievementsViewModel

    init() {
        let did = UserDefaults.standard.string(forKey: "deviceId") ?? ""
        self._vm = StateObject(wrappedValue: GirlAchievementsViewModel(deviceId: did))
    }

    var body: some View {
        NavigationView {
            Group {
                if vm.isLoading && vm.achievements.isEmpty {
                    loadingView
                } else if let err = vm.errorMessage {
                    errorView(err)
                } else if vm.achievements.isEmpty {
                    emptyView
                } else {
                    achievementsList
                }
            }
            .navigationTitle("Достижения")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("Назад")
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if vm.isLoading {
                        ProgressView()
                    }
                }
            }
        }
        .task { await vm.load() }
    }

    // MARK: - Список достижений

    private var achievementsList: some View {
        ScrollView {
            VStack(spacing: 0) {

                // Общий прогресс наверху
                overallProgressHeader
                    .padding()

                // Список достижений
                LazyVStack(spacing: 12) {
                    ForEach(vm.achievements) { ach in
                        GirlAchievementCard(
                            achievement: ach,
                            daysTogether: vm.daysTogether,
                            photos: vm.photos.filter { $0.deviceId == ach.deviceId },
                            publicURL: { path in
                                SupabaseClient.shared.publicURLForAchievementImage(path: path)
                            }
                        )
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
        }
        .background(
            LinearGradient(
                colors: [Color.pink.opacity(0.06), Color.purple.opacity(0.04), Color(.systemGroupedBackground)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .refreshable { await vm.load() }
    }

    // MARK: - Общий прогресс

    private var overallProgressHeader: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Открыто достижений")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(vm.unlockedCount)")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundColor(.pink)
                        Text("из \(vm.achievements.count)")
                            .font(.title3)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                ZStack {
                    Circle()
                        .stroke(Color.pink.opacity(0.2), lineWidth: 6)
                        .frame(width: 64, height: 64)
                    Circle()
                        .trim(from: 0, to: vm.overallProgress)
                        .stroke(
                            LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round)
                        )
                        .frame(width: 64, height: 64)
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.8), value: vm.overallProgress)
                    Text("\(Int(vm.overallProgress * 100))%")
                        .font(.caption)
                        .fontWeight(.bold)
                }
            }

            // Дни вместе
            HStack(spacing: 6) {
                Image(systemName: "calendar.heart.fill")
                    .foregroundColor(.pink)
                Text("Мы вместе \(vm.daysTogether) \(daysWord(vm.daysTogether))")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
        .padding(20)
        .background(.ultraThinMaterial)
        .cornerRadius(20)
        .shadow(color: .pink.opacity(0.08), radius: 8, x: 0, y: 3)
    }

    // MARK: - Состояния

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.3)
            Text("Загружаем достижения…")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 48))
                .foregroundColor(.orange)
            Text("Ошибка загрузки")
                .font(.headline)
            Text(message)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button("Повторить") {
                Task { await vm.load() }
            }
            .buttonStyle(.borderedProminent)
            .tint(.pink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyView: some View {
        VStack(spacing: 16) {
            Image(systemName: "rosette")
                .font(.system(size: 60))
                .foregroundColor(.pink.opacity(0.5))
            Text("Достижений пока нет")
                .font(.headline)
            Text("Они появятся здесь, когда будут добавлены")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func daysWord(_ n: Int) -> String {
        let mod10 = n % 10, mod100 = n % 100
        if mod100 >= 11 && mod100 <= 19 { return "дней" }
        switch mod10 {
        case 1: return "день"
        case 2, 3, 4: return "дня"
        default: return "дней"
        }
    }
}

// MARK: - Карточка достижения

struct GirlAchievementCard: View {

    let achievement: AchievementDTO
    let daysTogether: Int
    let photos: [AchievementPhotoDTO]
    let publicURL: (String) -> URL?

    @State private var isExpanded = false

    private var isUnlocked: Bool {
        daysTogether >= achievement.unlockDays
    }

    private var progress: Double {
        guard achievement.unlockDays > 0 else { return 1.0 }
        return min(Double(daysTogether) / Double(achievement.unlockDays), 1.0)
    }

    private var daysLeft: Int {
        max(achievement.unlockDays - daysTogether, 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            // Заголовок карточки
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 14) {

                    // Иконка статуса
                    ZStack {
                        Circle()
                            .fill(isUnlocked
                                ? LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                                : LinearGradient(colors: [Color(.systemGray4), Color(.systemGray5)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                            .frame(width: 48, height: 48)
                        Image(systemName: isUnlocked ? "star.fill" : "lock.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.white)
                    }

                    // Название и прогресс
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(achievement.title)
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            if isUnlocked {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                                    .font(.caption)
                            }
                        }

                        if isUnlocked {
                            Text("Открыто! 🎉")
                                .font(.caption)
                                .foregroundColor(.green)
                        } else {
                            Text("Осталось \(daysLeft) \(daysWordShort(daysLeft))")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        // Мини прогресс бар
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color(.systemGray5))
                                    .frame(height: 5)
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(
                                        isUnlocked
                                            ? LinearGradient(colors: [.green, .mint], startPoint: .leading, endPoint: .trailing)
                                            : LinearGradient(colors: [.pink, .purple], startPoint: .leading, endPoint: .trailing)
                                    )
                                    .frame(width: max(geo.size.width * progress, 5), height: 5)
                                    .animation(.spring(response: 0.6), value: progress)
                            }
                        }
                        .frame(height: 5)
                    }

                    Spacer()

                    // Количество дней и стрелка
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(achievement.unlockDays)")
                            .font(.headline)
                            .fontWeight(.bold)
                            .foregroundColor(isUnlocked ? .green : .secondary)
                        Text("дней")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .animation(.spring(), value: isExpanded)
                }
                .padding(16)
            }
            .buttonStyle(.plain)

            // Раскрытая часть
            if isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    Divider()
                        .padding(.horizontal, 16)

                    // Описание
                    if let desc = achievement.description, !desc.isEmpty {
                        Text(desc)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 16)
                    }

                    // Прогресс детальный
                    HStack {
                        Text("\(daysTogether) из \(achievement.unlockDays) дней")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(Int(progress * 100))%")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(isUnlocked ? .green : .pink)
                    }
                    .padding(.horizontal, 16)

                    // Фотографии достижения
                    if !achievement.photoPaths.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(achievement.photoPaths, id: \.self) { path in
                                    AchievementPhotoThumb(
                                        path: path,
                                        publicURL: publicURL
                                    )
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 4)
                        }
                    }

                    Spacer(minLength: 12)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(.background)
        .cornerRadius(20)
        .shadow(
            color: isUnlocked ? Color.green.opacity(0.12) : Color.black.opacity(0.06),
            radius: 8, x: 0, y: 3
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(
                    isUnlocked
                        ? LinearGradient(colors: [.green.opacity(0.4), .mint.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        : LinearGradient(colors: [Color.clear, Color.clear], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.5
                )
        )
    }

    private func daysWordShort(_ n: Int) -> String {
        let mod10 = n % 10, mod100 = n % 100
        if mod100 >= 11 && mod100 <= 19 { return "дн." }
        switch mod10 {
        case 1: return "день"
        case 2, 3, 4: return "дня"
        default: return "дней"
        }
    }
}

// MARK: - Фото миниатюра

struct AchievementPhotoThumb: View {
    let path: String
    let publicURL: (String) -> URL?

    var body: some View {
        let thumbPath = thumbnailPath(from: path)
        let url = publicURL(thumbPath) ?? publicURL(path)

        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: 80, height: 80)
                    .clipped()
                    .cornerRadius(12)
            case .failure:
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.systemGray5))
                    .frame(width: 80, height: 80)
                    .overlay(Image(systemName: "photo").foregroundColor(.secondary))
            case .empty:
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.systemGray6))
                    .frame(width: 80, height: 80)
                    .overlay(ProgressView().scaleEffect(0.7))
            @unknown default:
                EmptyView()
            }
        }
    }

    private func thumbnailPath(from path: String) -> String {
        let parts = path.components(separatedBy: "/")
        guard let last = parts.last else { return path }
        return parts.dropLast().joined(separator: "/") + "/thumb_" + last
    }
}

// MARK: - ViewModel

final class GirlAchievementsViewModel: ObservableObject {

    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var achievements: [AchievementDTO] = []
    @Published var photos: [AchievementPhotoDTO] = []
    @Published var daysTogether: Int = 0

    private let deviceId: String

    init(deviceId: String) {
        self.deviceId = deviceId
    }

    var unlockedCount: Int {
        achievements.filter { daysTogether >= $0.unlockDays }.count
    }

    var overallProgress: Double {
        guard !achievements.isEmpty else { return 0 }
        return Double(unlockedCount) / Double(achievements.count)
    }

    @MainActor
    func load() async {
        isLoading = true
        errorMessage = nil
        print("🏆 GirlAchievementsViewModel.load: deviceId=\(deviceId)")

        do {
            // Загружаем достижения, фото и события параллельно
            async let achTask = SupabaseClient.shared.fetchAchievements(for: deviceId)
            async let photosTask = SupabaseClient.shared.fetchAchievementPhotos(for: deviceId)
            async let eventsTask = SupabaseClient.shared.fetchEvents(limit: 200)

            let (loaded, loadedPhotos, events) = try await (achTask, photosTask, eventsTask)

            achievements = loaded.filter { $0.enabled }.sorted { $0.unlockDays < $1.unlockDays }
            photos = loadedPhotos

            // Вычисляем дни вместе
            let deviceEvents = events.filter { $0.deviceId == deviceId }
            if let oldest = deviceEvents.last {
                let ts = parseDate(oldest.createdAt) ?? Date()
                let days = Calendar.current.dateComponents([.day], from: ts, to: Date()).day ?? 0
                daysTogether = max(days, 0)
            }

            print("🏆 загружено: \(achievements.count) достижений, daysTogether=\(daysTogether)")
        } catch {
            errorMessage = error.localizedDescription
            print("❌ GirlAchievementsViewModel.load error: \(error)")
        }

        isLoading = false
    }

    private func parseDate(_ string: String) -> Date? {
        let formats = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd HH:mm:ss.SSSSSSXXXXX",
            "yyyy-MM-dd HH:mm:ssXXXXX",
            "yyyy-MM-dd HH:mm:ss.SSSSSSZ",
            "yyyy-MM-dd HH:mm:ssZ"
        ]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in formats {
            f.dateFormat = fmt
            if let d = f.date(from: string) { return d }
        }
        return nil
    }
}
