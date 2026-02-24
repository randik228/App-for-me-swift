import SwiftUI
import Combine

// MARK: - ViewModel

final class GirlTasksViewModel: ObservableObject {

    @Published var tasks: [TaskDTO] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var actionResult: ActionResult? = nil

    enum ActionResult: Identifiable {
        case success(String)
        case failure(String)
        var id: String {
            switch self {
            case .success(let s): return "s_\(s)"
            case .failure(let s): return "f_\(s)"
            }
        }
    }

    private let deviceId: String

    init(deviceId: String) { self.deviceId = deviceId }

    // Только enabled + не истёкшие
    var newTasks:       [TaskDTO] { tasks.filter { $0.status == .notAccepted && $0.enabled && !$0.isExpired } }
    var inProgressTasks:[TaskDTO] { tasks.filter { $0.status == .inProgress  && $0.enabled && !$0.isExpired } }
    var inReviewTasks:  [TaskDTO] { tasks.filter { $0.status == .inReview    && $0.enabled && !$0.isExpired } }
    var completedTasks: [TaskDTO] { tasks.filter { $0.status == .done        && $0.enabled } }

    @MainActor
    func load() async {
        isLoading = true; errorMessage = nil
        print("📋 GirlTasksViewModel.load: deviceId=\(deviceId)")
        do {
            tasks = try await SupabaseClient.shared.fetchTasks(for: deviceId)
            print("📋 loaded: \(tasks.count) заданий")
        } catch {
            errorMessage = error.localizedDescription
            print("❌ GirlTasksViewModel.load error: \(error)")
        }
        isLoading = false
    }

    @MainActor
    func accept(_ task: TaskDTO) async {
        print("📋 accept: \(task.title)")
        do {
            try await SupabaseClient.shared.updateTaskStatus(taskId: task.id, status: .inProgress)
            actionResult = .success("Задание «\(task.title)» принято!")
            await load()
        } catch {
            actionResult = .failure("Ошибка: \(error.localizedDescription)")
        }
    }

    @MainActor
    func submitForReview(_ task: TaskDTO) async {
        print("📋 submitForReview: \(task.title)")
        do {
            try await SupabaseClient.shared.updateTaskStatus(taskId: task.id, status: .inReview)
            actionResult = .success("«\(task.title)» отправлено на проверку!")
            await load()
        } catch {
            actionResult = .failure("Ошибка: \(error.localizedDescription)")
        }
    }
}

// MARK: - Экран заданий

struct GirlTasksScreen: View {

    @StateObject private var vm: GirlTasksViewModel
    @Environment(\.colorScheme) var colorScheme

    private var girlBg: Color {
        colorScheme == .dark
            ? Color(red: 0.12, green: 0.08, blue: 0.18)
            : Color(red: 1.0, green: 0.94, blue: 0.97)
    }

    init() {
        let did = UserDefaults.standard.string(forKey: "deviceId") ?? ""
        self._vm = StateObject(wrappedValue: GirlTasksViewModel(deviceId: did))
    }

    var body: some View {
        NavigationView {
            Group {
                if vm.isLoading && vm.tasks.isEmpty {
                    loadingView
                } else if let err = vm.errorMessage {
                    errorView(err)
                } else if vm.tasks.filter({ $0.enabled }).isEmpty {
                    emptyView
                } else {
                    tasksList
                }
            }
            .navigationTitle("Задания")
            .navigationBarTitleDisplayMode(.large)
            .background(girlBg.ignoresSafeArea())
            .toolbar {
                if vm.isLoading {
                    ToolbarItem(placement: .navigationBarTrailing) { ProgressView() }
                }
            }
        }
        .task { await vm.load() }
        .alert(item: $vm.actionResult) { result in
            switch result {
            case .success(let msg):
                return Alert(title: Text("✅"), message: Text(msg), dismissButton: .default(Text("OK")))
            case .failure(let msg):
                return Alert(title: Text("Ошибка"), message: Text(msg), dismissButton: .cancel(Text("OK")))
            }
        }
    }

    // MARK: - Список секций

    private var tasksList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !vm.newTasks.isEmpty {
                    taskSection(title: "Новые задания",  icon: "star.fill",           color: .pink,   tasks: vm.newTasks)
                }
                if !vm.inProgressTasks.isEmpty {
                    taskSection(title: "В процессе",     icon: "flame.fill",          color: .orange, tasks: vm.inProgressTasks)
                }
                if !vm.inReviewTasks.isEmpty {
                    taskSection(title: "На проверке",    icon: "clock.fill",          color: .purple, tasks: vm.inReviewTasks)
                }
                if !vm.completedTasks.isEmpty {
                    taskSection(title: "Выполнено",      icon: "checkmark.seal.fill", color: .green,  tasks: vm.completedTasks)
                }
                Spacer(minLength: 20)
            }
            .padding(.top, 16)
        }
        .background(girlBg.ignoresSafeArea())
        .refreshable { await vm.load() }
    }

    private func taskSection(title: String, icon: String, color: Color, tasks: [TaskDTO]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundColor(color)
                Text(title).font(.title3).fontWeight(.bold)
                Spacer()
                Text("\(tasks.count)")
                    .font(.caption).fontWeight(.semibold).foregroundColor(color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(color.opacity(0.12)).cornerRadius(10)
            }
            .padding(.horizontal)

            ForEach(tasks) { task in
                GirlTaskCard(task: task) {
                    Task { await vm.accept(task) }
                } onSubmit: {
                    Task { await vm.submitForReview(task) }
                }
                .padding(.horizontal)
            }
        }
    }

    // MARK: - Состояния

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView().scaleEffect(1.3)
            Text("Загружаем задания…").font(.subheadline).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorView(_ msg: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 48)).foregroundColor(.orange)
            Text("Ошибка загрузки").font(.headline)
            Text(msg).font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center).padding(.horizontal, 32)
            Button("Повторить") { Task { await vm.load() } }.buttonStyle(.borderedProminent).tint(.pink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyView: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle").font(.system(size: 60)).foregroundColor(.pink.opacity(0.5))
            Text("Заданий пока нет").font(.headline)
            Text("Задания появятся здесь, когда любимый их добавит")
                .font(.subheadline).foregroundColor(.secondary)
                .multilineTextAlignment(.center).padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Карточка задания

struct GirlTaskCard: View {

    let task: TaskDTO
    let onAccept: () -> Void
    let onSubmit: () -> Void

    @State private var isActing = false
    @State private var now = Date()
    private let timer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    private var difficultyColor: Color {
        switch task.difficulty {
        case .easy:   return .green
        case .normal: return .orange
        case .hard:   return .red
        }
    }

    private var difficultyLabel: String {
        switch task.difficulty {
        case .easy:   return "Легко"
        case .normal: return "Средне"
        case .hard:   return "Сложно"
        }
    }

    private var statusColor: Color {
        switch task.status {
        case .notAccepted: return task.isNotYetAvailable ? .gray : .pink
        case .inProgress:  return .orange
        case .inReview:    return .purple
        case .done:        return .green
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {

            // Заголовок + награда
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.title.isEmpty ? "(без названия)" : task.title)
                        .font(.subheadline).fontWeight(.semibold)
                        .fixedSize(horizontal: false, vertical: true)
                    if let desc = task.description, !desc.isEmpty {
                        Text(desc).font(.caption).foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                if task.rewardHearts > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "heart.fill").font(.caption2).foregroundColor(.pink)
                        Text("+\(task.rewardHearts)").font(.caption).fontWeight(.bold)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.pink.opacity(0.1)).cornerRadius(10)
                }
            }

            // Теги: сложность + повтор
            HStack(spacing: 8) {
                Text(difficultyLabel)
                    .font(.caption2).fontWeight(.semibold).foregroundColor(difficultyColor)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(difficultyColor.opacity(0.12)).cornerRadius(8)

                if task.repeatRule != .none {
                    HStack(spacing: 3) {
                        Image(systemName: "repeat").font(.caption2)
                        Text(task.repeatRule.girlShortTitle).font(.caption2)
                    }
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color(.systemGray6)).cornerRadius(8)
                }
                Spacer()
            }

            // Временные метки
            timeInfoView

            // Кнопки действий по статусу
            switch task.status {
            case .notAccepted:
                if task.isNotYetAvailable {
                    unavailableBadge
                } else {
                    actionButton(
                        label: "Принять задание",
                        icon: "hand.thumbsup.fill",
                        gradient: [.pink, .purple.opacity(0.8)],
                        action: onAccept
                    )
                }

            case .inProgress:
                actionButton(
                    label: "Отправить на проверку",
                    icon: "paperplane.fill",
                    gradient: [.orange, .red.opacity(0.8)],
                    action: onSubmit
                )

            case .inReview:
                statusBadge(label: "Ожидаем проверки…", icon: "clock.fill", color: .purple)

            case .done:
                statusBadge(
                    label: task.rewardHearts > 0 ? "Выполнено! +\(task.rewardHearts) ❤️" : "Выполнено!",
                    icon: "checkmark.circle.fill",
                    color: .green
                )
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(20)
        .shadow(color: difficultyColor.opacity(0.25), radius: 12, x: 0, y: 4)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(difficultyColor.opacity(0.5), lineWidth: 1.5))
        .onReceive(timer) { now = $0 }
    }

    // MARK: - Временные метки

    @ViewBuilder
    private var timeInfoView: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Доступно через...
            if task.isNotYetAvailable, let avail = task.availableAt {
                HStack(spacing: 5) {
                    Image(systemName: "hourglass").font(.caption2).foregroundColor(.secondary)
                    Text("Доступно через \(relativeFuture(avail))")
                        .font(.caption).foregroundColor(.secondary)
                }
            }

            // Истекает через...
            if let exp = task.expiresAt, exp > now, !task.isNotYetAvailable {
                let isUrgent = exp.timeIntervalSince(now) < 3600 // < 1 часа
                HStack(spacing: 5) {
                    Image(systemName: "timer").font(.caption2)
                        .foregroundColor(isUrgent ? .red : .secondary)
                    Text("Истекает через \(relativeFuture(exp))")
                        .font(.caption)
                        .foregroundColor(isUrgent ? .red : .secondary)
                        .fontWeight(isUrgent ? .semibold : .regular)
                }
            }
        }
    }

    // MARK: - Недоступный бейдж

    private var unavailableBadge: some View {
        HStack {
            Image(systemName: "lock.fill").foregroundColor(.secondary)
            if let avail = task.availableAt {
                Text("Будет доступно через \(relativeFuture(avail))")
                    .font(.subheadline).foregroundColor(.secondary)
            } else {
                Text("Пока недоступно")
                    .font(.subheadline).foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }

    // MARK: - Форматирование времени

    private func relativeFuture(_ date: Date) -> String {
        let diff = date.timeIntervalSince(now)
        guard diff > 0 else { return "скоро" }
        let minutes = Int(diff / 60)
        let hours   = Int(diff / 3600)
        let days    = Int(diff / 86400)
        if days >= 1 {
            return "\(days) \(dayWord(days))"
        } else if hours >= 1 {
            let mins = minutes % 60
            return mins > 0 ? "\(hours) ч \(mins) мин" : "\(hours) ч"
        } else {
            return "\(max(1, minutes)) мин"
        }
    }

    private func dayWord(_ n: Int) -> String {
        let m10 = n % 10, m100 = n % 100
        if m100 >= 11 && m100 <= 19 { return "дней" }
        switch m10 {
        case 1: return "день"
        case 2, 3, 4: return "дня"
        default: return "дней"
        }
    }

    // MARK: - Вспомогательные компоненты

    private func actionButton(label: String, icon: String, gradient: [Color], action: @escaping () -> Void) -> some View {
        Button {
            guard !isActing else { return }
            isActing = true
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { isActing = false }
        } label: {
            HStack {
                if isActing {
                    ProgressView().scaleEffect(0.8).tint(.white)
                } else {
                    Image(systemName: icon)
                }
                Text(label).fontWeight(.semibold)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(LinearGradient(colors: gradient, startPoint: .leading, endPoint: .trailing))
            .cornerRadius(12)
        }
        .disabled(isActing)
    }

    private func statusBadge(label: String, icon: String, color: Color) -> some View {
        HStack {
            Image(systemName: icon).foregroundColor(color)
            Text(label).font(.subheadline).fontWeight(.semibold).foregroundColor(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.08))
        .cornerRadius(12)
    }
}

// MARK: - Расширение для краткого названия повтора

private extension TaskRepeatRule {
    var girlShortTitle: String {
        switch self {
        case .none:      return ""
        case .every3sec: return "3 сек"
        case .hourly:    return "1 ч"
        case .every12h:  return "12 ч"
        case .daily:     return "24 ч"
        case .every3d:   return "3 дня"
        case .weekly:    return "7 дней"
        case .every14d:  return "14 дней"
        case .monthly:   return "месяц"
        }
    }
}
