import SwiftUI
import Combine

struct GirlAchievementsScreen: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var pairSession: PairSession
    @StateObject private var vm: GirlAchievementsViewModel
    @State private var selectedAchievement: AchievementDTO? = nil
    @Environment(\.colorScheme) var colorScheme

    private var girlBg: Color {
        colorScheme == .dark
            ? Color(red: 0.12, green: 0.08, blue: 0.18)
            : Color(red: 1.0, green: 0.94, blue: 0.97)
    }

    init() {
        let did = UserDefaults.standard.string(forKey: "deviceId") ?? ""
        self._vm = StateObject(wrappedValue: GirlAchievementsViewModel(deviceId: did))
    }

    private func daysWord(_ n: Int) -> String {
        let mod10 = n % 10
        let mod100 = n % 100
        if mod100 >= 11 && mod100 <= 19 {
            return "дней"
        }
        if mod10 == 1 { return "день" }
        if mod10 == 2 || mod10 == 3 || mod10 == 4 { return "дня" }
        return "дней"
    }

    private var daysTogetherText: String {
        let days = vm.daysTogether
        let word = daysWord(days)
        return "Мы вместе уже \(days) \(word) 💕"
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    headerView
                    contentView
                }
            }
            .background(girlBg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Text("🏆 Достижения")
                        .font(.system(size: 16, weight: .semibold))
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .task { await vm.load() }
    }

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Наши достижения 🏆")
                .font(.system(size: 22, weight: .bold))
            Text(daysTogetherText)
                .font(.system(size: 14))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var contentView: some View {
        if vm.isLoading && vm.achievements.isEmpty {
            loadingView
        } else if vm.achievements.isEmpty {
            emptyView
        } else {
            achievementsListView
        }
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView().scaleEffect(1.2)
            Text("Загружаем достижения…")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Text("🏆").font(.system(size: 48))
            Text("Достижений пока нет").font(.headline)
            Text("Они появятся здесь, когда будут добавлены")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private var achievementsListView: some View {
        VStack(spacing: 12) {
            ForEach(vm.achievements) { ach in
                GirlAchievementRow(
                    achievement: ach,
                    daysTogether: vm.daysTogether,
                    photos: vm.photos.filter { ach.photoPaths.contains($0.path) },
                    publicURL: { SupabaseClient.shared.publicURLForAchievementImage(path: $0) }
                )
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 24)
    }
}

// MARK: - Строка достижения

struct GirlAchievementRow: View {
    let achievement: AchievementDTO
    let daysTogether: Int
    let photos: [AchievementPhotoDTO]
    let publicURL: (String) -> URL?

    @State private var showDetail = false

    private var isUnlocked: Bool { daysTogether >= achievement.unlockDays }

    var body: some View {
        Button {
            if isUnlocked { showDetail = true }
        } label: {
            VStack(alignment: .leading, spacing: 6) {

                Text(achievement.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.primary)

                if let desc = achievement.description, !desc.isEmpty {
                    Text(desc)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 6) {
                    if isUnlocked {
                        Text("Открыто ✅")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.green)
                        Text("•")
                            .foregroundColor(.secondary)
                        Text("Нажми, чтобы посмотреть")
                            .font(.system(size: 13))
                            .foregroundColor(.green)
                    } else {
                        Text("🔒 Откроется через \(achievement.unlockDays - daysTogether) дн.")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(16)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showDetail) {
            GirlAchievementDetailScreen(
                achievement: achievement,
                photos: photos,
                publicURL: publicURL
            )
            .presentationBackground(.clear)
            .presentationDetents([.large])
        }
    }
}

// MARK: - Детальный экран достижения

struct GirlAchievementDetailScreen: View {
    @Environment(\.dismiss) private var dismiss
    let achievement: AchievementDTO
    let photos: [AchievementPhotoDTO]
    let publicURL: (String) -> URL?

    @State private var currentIndex: Int = 0

    private var allPaths: [String] { achievement.photoPaths }
    private var total: Int { allPaths.count }

    // Бесконечный свайп — дублируем массив
    private var infinitePaths: [String] {
        guard total > 1 else { return allPaths }
        return allPaths + allPaths + allPaths
    }
    private var infiniteStartIndex: Int { total }

    var body: some View {
        ZStack {
            // Затемнённый фон
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            // Карточка по центру
            VStack(spacing: 0) {
                // Навбар
                HStack {
                    Text(achievement.title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.primary)
                    Spacer()
                    Button { dismiss() } label: {
                        Text("Закрыть")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(Color(red: 0.55, green: 0.35, blue: 1.0))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 12)

                if total == 0 {
                    VStack(spacing: 12) {
                        Text("🌟").font(.system(size: 48))
                        Text("Фото ещё не добавлены")
                            .font(.headline)
                            .foregroundColor(.secondary)
                        if let desc = achievement.description, !desc.isEmpty {
                            Text(desc)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    // Бесконечный свайп
                    InfinitePhotoCarousel(
                        paths: allPaths,
                        publicURL: publicURL,
                        currentIndex: $currentIndex
                    )
                    .frame(height: UIScreen.main.bounds.width * 0.85)
                    .padding(.horizontal, 16)

                    // Описание + точки + счётчик
                    VStack(spacing: 10) {
                        if let desc = achievement.description, !desc.isEmpty {
                            Text(desc)
                                .font(.system(size: 15))
                                .foregroundColor(.primary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        }

                        if total > 1 {
                            HStack(spacing: 7) {
                                ForEach(0..<total, id: \.self) { i in
                                    Circle()
                                        .fill(i == currentIndex
                                              ? Color(red: 0.95, green: 0.3, blue: 0.5)
                                              : Color(.systemGray4))
                                        .frame(
                                            width: i == currentIndex ? 9 : 7,
                                            height: i == currentIndex ? 9 : 7
                                        )
                                        .animation(.easeInOut(duration: 0.2), value: currentIndex)
                                }
                            }

                            HStack {
                                Button {
                                    currentIndex = (currentIndex - 1 + total) % total
                                } label: {
                                    Text("‹ Предыдущее")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(Color(red: 0.55, green: 0.35, blue: 1.0))
                                }

                                Spacer()

                                Text("\(currentIndex + 1) / \(total)")
                                    .font(.system(size: 14))
                                    .foregroundColor(.secondary)

                                Spacer()

                                Button {
                                    currentIndex = (currentIndex + 1) % total
                                } label: {
                                    Text("Следующее ›")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(Color(red: 0.55, green: 0.35, blue: 1.0))
                                }
                            }
                            .padding(.horizontal, 28)
                        }
                    }
                    .padding(.top, 14)
                    .padding(.bottom, 20)
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(24)
            .shadow(color: .black.opacity(0.3), radius: 20, x: 0, y: 10)
            .padding(.horizontal, 12)
            .frame(maxHeight: UIScreen.main.bounds.height * 0.75)
        }
    }
}

// MARK: - Бесконечная карусель

private struct InfinitePhotoCarousel: View {
    let paths: [String]
    let publicURL: (String) -> URL?
    @Binding var currentIndex: Int

    private var total: Int { paths.count }

    // Тройной массив для иллюзии бесконечности
    private var extendedPaths: [String] { paths + paths + paths }
    @State private var innerIndex: Int = 0

    var body: some View {
        TabView(selection: $innerIndex) {
            ForEach(Array(extendedPaths.enumerated()), id: \.offset) { idx, path in
                PhotoSlide(url: publicURL(path))
                    .tag(idx)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .onAppear {
            innerIndex = total // Стартуем с середины
        }
        .onChange(of: innerIndex) { newVal in
            // Обновляем реальный индекс
            currentIndex = newVal % total

            // Прыгаем в середину без анимации для бесконечности
            if newVal < total {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    innerIndex = newVal + total
                }
            } else if newVal >= total * 2 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    innerIndex = newVal - total
                }
            }
        }
    }
}

// MARK: - Слайд фото

private struct PhotoSlide: View {
    let url: URL?

    var body: some View {
        GeometryReader { geo in
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .cornerRadius(20)
                case .failure:
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color(.systemGray5))
                        .frame(width: geo.size.width, height: geo.size.height)
                        .overlay(
                            Image(systemName: "photo")
                                .font(.system(size: 40))
                                .foregroundColor(.secondary)
                        )
                case .empty:
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color(.systemGray6))
                        .frame(width: geo.size.width, height: geo.size.height)
                        .overlay(ProgressView())
                @unknown default:
                    EmptyView()
                }
            }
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
                image.resizable().scaledToFill()
                    .frame(width: 80, height: 80).clipped().cornerRadius(12)
            case .failure:
                RoundedRectangle(cornerRadius: 12).fill(Color(.systemGray5))
                    .frame(width: 80, height: 80)
                    .overlay(Image(systemName: "photo").foregroundColor(.secondary))
            case .empty:
                RoundedRectangle(cornerRadius: 12).fill(Color(.systemGray6))
                    .frame(width: 80, height: 80)
                    .overlay(ProgressView().scaleEffect(0.7))
            @unknown default: EmptyView()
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

    init(deviceId: String) { self.deviceId = deviceId }

    var unlockedCount: Int { achievements.filter { daysTogether >= $0.unlockDays }.count }
    var overallProgress: Double {
        guard !achievements.isEmpty else { return 0 }
        return Double(unlockedCount) / Double(achievements.count)
    }

    @MainActor
    func load() async {
        isLoading = true
        errorMessage = nil

        do {
            async let achTask = SupabaseClient.shared.fetchAchievements(for: deviceId)
            async let photosTask = SupabaseClient.shared.fetchAchievementPhotos(for: deviceId)
            async let eventsTask = SupabaseClient.shared.fetchEvents(limit: 200)

            let (loaded, loadedPhotos, events) = try await (achTask, photosTask, eventsTask)

            achievements = loaded.filter { $0.enabled }.sorted { $0.unlockDays < $1.unlockDays }
            photos = loadedPhotos

            let deviceEvents = events.filter { $0.deviceId == deviceId }
            if let oldest = deviceEvents.last {
                let ts = parseDate(oldest.createdAt) ?? Date()
                daysTogether = max(Calendar.current.dateComponents([.day], from: ts, to: Date()).day ?? 0, 0)
            }
        } catch {
            errorMessage = error.localizedDescription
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
        for fmt in formats { f.dateFormat = fmt; if let d = f.date(from: string) { return d } }
        return nil
    }
}
