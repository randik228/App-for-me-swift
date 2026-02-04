import SwiftUI
import Combine

// MARK: - Разделы контента

enum ContentSection: String, CaseIterable, Identifiable {
    case store = "Товары магазина"
    case compliments = "Комплименты"
    case tasks = "Задания"

    var id: String { rawValue }
}

// MARK: - Экран выбора раздела

struct ContentEditorScreen: View {

    @EnvironmentObject var viewModel: EventsViewModel

    @State private var selectedSection: ContentSection = .store
    @State private var selectedDeviceId: String? = nil

    /// Устройство, для которого реально редактируем контент
    private var effectiveDeviceId: String? {
        selectedDeviceId
        ?? viewModel.trackedDeviceId
        ?? viewModel.allDeviceIds.first
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {

                // ------------ выбор устройства -------------
                devicePicker

                // ------------ выбор раздела -------------
                Picker("Раздел", selection: $selectedSection) {
                    ForEach(ContentSection.allCases) { section in
                        Text(section.rawValue).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)

                Divider()

                // ------------ сам редактор -------------
                contentEditor
            }
            .navigationTitle("Контент")
            .onAppear {
                if selectedDeviceId == nil {
                    selectedDeviceId = viewModel.trackedDeviceId ?? viewModel.allDeviceIds.first
                }
            }
        }
    }

    @ViewBuilder
    private var devicePicker: some View {
        if viewModel.allDeviceIds.isEmpty {
            Text("Пока нет устройств.\nОткрой её приложение, чтобы появились события и устройства.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding()
        } else {
            Picker(
                "Устройство",
                selection: Binding(
                    get: { effectiveDeviceId ?? "" },
                    set: { newValue in
                        selectedDeviceId = newValue
                    }
                )
            ) {
                ForEach(viewModel.allDeviceIds, id: \.self) { id in
                    Text(viewModel.deviceName(for: id))
                        .tag(id)
                }
            }
            .pickerStyle(.menu)
            .padding([.horizontal, .top])
        }
    }

    @ViewBuilder
    private var contentEditor: some View {
        if let deviceId = effectiveDeviceId {
            switch selectedSection {
            case .store:
                StoreItemsEditorView(deviceId: deviceId)
            case .compliments:
                ComplimentsEditorView(deviceId: deviceId)
            case .tasks:
                TasksEditorView(deviceId: deviceId)
            }
        } else {
            Text("Нет выбранного устройства для редактирования контента.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////
// MARK: - ЗАДАНИЯ (Tasks) — адаптировано к твоим моделям
////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////

extension TaskStatus {
    var title: String {
        switch self {
        case .notAccepted: return "не принято"
        case .inProgress:  return "в процессе"
        case .inReview:    return "на проверке"
        case .done:        return "выполнено"
        }
    }
}

extension TaskDifficulty {
    var title: String {
        switch self {
        case .easy: return "легко"
        case .normal: return "нормально"
        case .hard: return "сложно"
        }
    }
}

extension TaskRepeatRule {
    var title: String {
        switch self {
        case .none: return "не повторять"
        case .every3sec: return "каждые 3 секунды"
        case .hourly: return "каждый час"
        case .every12h: return "каждые 12 часов"
        case .daily: return "каждые 24 часа"
        case .every3d: return "каждые 3 дня"
        case .weekly: return "каждые 7 дней"
        case .every14d: return "каждые 14 дней"
        case .monthly: return "каждый месяц"
        }
    }
}

struct TasksEditorView: View {
    @StateObject private var viewModel = TasksEditorViewModel()
    @State private var editingTask: TaskDTO?

    let deviceId: String

    var body: some View {
        VStack {
            tasksContent
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    editingTask = TaskDTO(
                        id: UUID().uuidString,
                        deviceId: deviceId,
                        title: "",
                        description: nil,
                        enabled: true,
                        status: .notAccepted,
                        difficulty: .normal,
                        repeatRule: .none,
                        startsAt: nil,
                        endsAt: nil,
                        rewardHearts: 0 // 👈 добавили поле награды по умолчанию
                    )
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await viewModel.load(deviceId: deviceId) }
        .onChange(of: deviceId) { _, newId in
            Task { await viewModel.load(deviceId: newId) }
        }
        .sheet(item: $editingTask) { task in
            TaskEditSheet(task: task) { updated in
                Task {
                    await viewModel.save(updated)
                    await viewModel.load(deviceId: deviceId)
                }
            }
        }
    }

    @ViewBuilder
    private var tasksContent: some View {
        if viewModel.isLoading {
            ProgressView("Загружаем задания...")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = viewModel.error {
            errorView(error)
        } else {
            tasksList
        }
    }

    @ViewBuilder
    private var tasksList: some View {
        List {
            ForEach(viewModel.items, id: \.id) { t in
                TaskRowView(task: t, onActivate: t.status == .done ? {
                    Task {
                        await viewModel.setStatus(taskId: t.id, status: .notAccepted)
                        await viewModel.load(deviceId: deviceId)
                    }
                } : nil)
                .contentShape(Rectangle())
                .onTapGesture {
                    // Блокируем открытие редактора, если задание выполнено
                    if t.status != .done {
                        editingTask = t
                    }
                }
                .modifier(TaskSwipeActions(
                    task: t,
                    onToggle: {
                        var copy = t
                        copy.enabled.toggle()
                        Task {
                            await viewModel.save(copy)
                            await viewModel.load(deviceId: deviceId)
                        }
                    },
                    onDelete: {
                        Task {
                            await viewModel.delete(taskId: t.id)
                            await viewModel.load(deviceId: deviceId)
                        }
                    }
                ))
            }
        }
    }

    @ViewBuilder
    private func errorView(_ error: String) -> some View {
        VStack(spacing: 8) {
            Text("Ошибка")
                .font(.headline)
            Text(error)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundColor(.red)
            Button("Повторить") {
                Task { await viewModel.load(deviceId: deviceId) }
            }
            .padding(.top, 8)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TaskSwipeActions: ViewModifier {
    let task: TaskDTO
    let onToggle: () -> Void
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        // Для выполненных заданий полностью отключаем свайпы
        if task.status == .done {
            content
        } else {
            content.swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if task.enabled {
                    Button(task.enabled ? "Выключить" : "Включить", action: onToggle)
                        .tint(task.enabled ? .gray : .green)
                } else {
                    Button("Удалить", role: .destructive, action: onDelete)
                        .tint(.red)
                }
            }
        }
    }
}

private struct TaskRowView: View {
    let task: TaskDTO
    var onActivate: (() -> Void)? = nil

    private var titleText: String {
        task.title.isEmpty ? "(без названия)" : task.title
    }

    private var windowText: String? {
        guard let s = task.startsAt, let e = task.endsAt else { return nil }
        let from = s.formatted(date: .abbreviated, time: .shortened)
        let to = e.formatted(date: .abbreviated, time: .shortened)
        return "⏳ \(from) → \(to)"
    }

    private var repeatText: String? {
        task.repeatRule == .none ? nil : "🔁 \(task.repeatRule.title)"
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(titleText)
                            .font(.subheadline)
                            .fontWeight(.semibold)

                        // 👇 бейдж награды
                        if task.rewardHearts > 0 {
                            HStack(spacing: 4) {
                                Text("+\(task.rewardHearts)")
                                Image(systemName: "heart.fill")
                            }
                            .font(.caption2)
                            .foregroundColor(.red)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.red.opacity(0.12))
                            .cornerRadius(6)
                            .accessibilityLabel("Награда \(task.rewardHearts) сердечек")
                        }
                    }

                    Text("Статус: \(task.status.title)")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text("Сложность: \(task.difficulty.title)")
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    if let desc = task.description, !desc.isEmpty {
                        Text(desc)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }

                    if let window = windowText {
                        Text(window)
                            .font(.caption2)
                            .foregroundColor(.orange)
                    }

                    if let r = repeatText {
                        Text(r)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                if !task.enabled {
                    Text("выключено")
                        .font(.caption2)
                        .foregroundColor(.red)
                }
            }
            // Кнопка "Активировать" только для выполненных
            if task.status == .done, let onActivate {
                Button {
                    onActivate()
                } label: {
                    Text("Активировать")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundColor(.accentColor)
                        .cornerRadius(8)
                }
                .buttonStyle(.borderless) // 👈 чтобы в List нажатие не превращалось в свайп
                .padding(6)
            }
        }
    }
}

struct TaskEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State var task: TaskDTO
    var onSave: (TaskDTO) -> Void

    @State private var timeLimited: Bool = false
    @State private var startsAt: Date = Date()
    @State private var endsAt: Date = Date().addingTimeInterval(3600)

    @State private var repeatRule: TaskRepeatRule = .none

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Основное")) {
                    TextField("Название", text: $task.title)
                    TextField("Описание", text: Binding($task.description, replacingNilWith: ""))
                }

                // Статус показываем только для информации, без возможности менять
                Section(header: Text("Статус")) {
                    HStack {
                        Text("Текущий статус")
                        Spacer()
                        Text(task.status.title)
                            .foregroundColor(.secondary)
                    }

                    Picker("Сложность", selection: $task.difficulty) {
                        ForEach(TaskDifficulty.allCases, id: \.self) { d in
                            Text(d.title).tag(d)
                        }
                    }
                    .pickerStyle(.menu)

                    Toggle("Включено", isOn: $task.enabled)
                }

                // 👇 Новая секция с наградой
                Section(header: Text("Награда")) {
                    Stepper(
                        value: $task.rewardHearts,
                        in: 0...10_000,
                        step: 1
                    ) {
                        HStack {
                            Text("Сердечки")
                            Spacer()
                            Text("\(task.rewardHearts) ❤️")
                                .foregroundColor(task.rewardHearts > 0 ? .red : .secondary)
                        }
                    }
                }

                Section(header: Text("Ограничение по времени")) {
                    Toggle("Ограничено по времени", isOn: $timeLimited)

                    if timeLimited {
                        DatePicker("Начало", selection: $startsAt, displayedComponents: [.date, .hourAndMinute])
                        DatePicker("Конец", selection: $endsAt, in: startsAt..., displayedComponents: [.date, .hourAndMinute])
                    }
                }

                Section(header: Text("Периодичность")) {
                    Picker("Частота", selection: $repeatRule) {
                        ForEach(TaskRepeatRule.allCases, id: \.self) { r in
                            Text(r.title).tag(r)
                        }
                    }
                    .pickerStyle(.menu) // чтобы не пушило новый экран и не лагало
                }
            }
            .navigationTitle("Задание")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отменить") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        if timeLimited {
                            task.startsAt = startsAt
                            task.endsAt = endsAt
                        } else {
                            task.startsAt = nil
                            task.endsAt = nil
                        }

                        task.repeatRule = repeatRule
                        // Статус не меняем здесь — он управляется приложением девушки/процессом

                        onSave(task)
                        dismiss()
                    }
                    .disabled(timeLimited && endsAt <= startsAt)
                }
            }
            .onAppear {
                timeLimited = (task.startsAt != nil || task.endsAt != nil)
                if let s = task.startsAt { startsAt = s }
                if let e = task.endsAt { endsAt = e }
                repeatRule = task.repeatRule
            }
        }
    }
}

////////////////////////////////////////////////////////////
// MARK: - МАГАЗИН
////////////////////////////////////////////////////////////

enum StoreItemSource {
    case regular   // из store_items
    case limited   // из limited_store_items
    case new       // только что создан в редакторе
}

struct EditableStoreItem: Identifiable, Equatable {
    let id: String

    var source: StoreItemSource
    var deviceId: String?
    var title: String
    var description: String?
    var priceHearts: Int
    var emoji: String
    var maxQuantity: Int?
    var enabled: Bool

    var isLimited: Bool
    var startsAt: Date?
    var endsAt: Date?

    init(from dto: StoreItemDTO) {
        self.id = dto.id
        self.source = .regular
        self.deviceId = dto.deviceId
        self.title = dto.title
        self.description = dto.description
        self.priceHearts = dto.priceHearts
        self.emoji = dto.emoji
        self.maxQuantity = dto.maxQuantity
        self.enabled = dto.enabled
        self.isLimited = false
        self.startsAt = nil
        self.endsAt = nil
    }

    init(from dto: LimitedStoreItemDTO) {
        self.id = dto.id
        self.source = .limited
        self.deviceId = dto.deviceId
        self.title = dto.title
        self.description = dto.description
        self.priceHearts = dto.priceHearts
        self.emoji = dto.emoji
        self.maxQuantity = dto.maxQuantity
        self.enabled = dto.enabled
        self.isLimited = true
        self.startsAt = dto.startsAt
        self.endsAt = dto.endsAt
    }

    init(newId: String, deviceId: String) {
        self.id = newId
        self.source = .new
        self.deviceId = deviceId
        self.title = ""
               self.description = nil
        self.priceHearts = 1
        self.emoji = "❤️"
        self.maxQuantity = nil
        self.enabled = true
        self.isLimited = false
        self.startsAt = nil
        self.endsAt = nil
    }
}

@MainActor
final class StoreItemsEditorViewModel: ObservableObject {
    @Published var items: [EditableStoreItem] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    func load(for deviceId: String) async {
        isLoading = true
        errorMessage = nil
        do {
            let regular = try await SupabaseClient.shared.fetchStoreItems(for: deviceId)
            let limited = try await SupabaseClient.shared.fetchLimitedStoreItems(for: deviceId)

            let all: [EditableStoreItem] =
                regular.map { EditableStoreItem(from: $0) } +
                limited.map { EditableStoreItem(from: $0) }

            self.items = all.sorted { $0.priceHearts < $1.priceHearts }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func save(item: EditableStoreItem, for deviceId: String) async {
        do {
            var edited = item
            edited.deviceId = deviceId

            if !edited.isLimited {
                edited.startsAt = nil
                edited.endsAt = nil
            }

            switch (item.source, edited.isLimited) {
            case (.regular, false):
                try await SupabaseClient.shared.saveStoreItem(
                    StoreItemDTO(
                        id: edited.id,
                        deviceId: deviceId,
                        title: edited.title,
                        description: edited.description,
                        priceHearts: edited.priceHearts,
                        emoji: edited.emoji,
                        maxQuantity: edited.maxQuantity,
                        enabled: edited.enabled
                    )
                )

            case (.limited, true):
                guard let start = edited.startsAt, let end = edited.endsAt else { break }
                try await SupabaseClient.shared.saveLimitedStoreItem(
                    LimitedStoreItemDTO(
                        id: edited.id,
                        deviceId: deviceId,
                        title: edited.title,
                        description: edited.description,
                        priceHearts: edited.priceHearts,
                        emoji: edited.emoji,
                        maxQuantity: edited.maxQuantity,
                        enabled: edited.enabled,
                        startsAt: start,
                        endsAt: end
                    )
                )

            case (.regular, true):
                try await SupabaseClient.shared.deleteStoreItem(id: edited.id)
                guard let start = edited.startsAt, let end = edited.endsAt else { break }
                try await SupabaseClient.shared.saveLimitedStoreItem(
                    LimitedStoreItemDTO(
                        id: edited.id,
                        deviceId: deviceId,
                        title: edited.title,
                        description: edited.description,
                        priceHearts: edited.priceHearts,
                        emoji: edited.emoji,
                        maxQuantity: edited.maxQuantity,
                        enabled: edited.enabled,
                        startsAt: start,
                        endsAt: end
                    )
                )

            case (.limited, false):
                try await SupabaseClient.shared.deleteLimitedStoreItem(id: edited.id)
                try await SupabaseClient.shared.saveStoreItem(
                    StoreItemDTO(
                        id: edited.id,
                        deviceId: deviceId,
                        title: edited.title,
                        description: edited.description,
                        priceHearts: edited.priceHearts,
                        emoji: edited.emoji,
                        maxQuantity: edited.maxQuantity,
                        enabled: edited.enabled
                    )
                )

            case (.new, false):
                try await SupabaseClient.shared.saveStoreItem(
                    StoreItemDTO(
                        id: edited.id,
                        deviceId: deviceId,
                        title: edited.title,
                        description: edited.description,
                        priceHearts: edited.priceHearts,
                        emoji: edited.emoji,
                        maxQuantity: edited.maxQuantity,
                        enabled: edited.enabled
                    )
                )

            case (.new, true):
                guard let start = edited.startsAt, let end = edited.endsAt else { break }
                try await SupabaseClient.shared.saveLimitedStoreItem(
                    LimitedStoreItemDTO(
                        id: edited.id,
                        deviceId: deviceId,
                        title: edited.title,
                        description: edited.description,
                        priceHearts: edited.priceHearts,
                        emoji: edited.emoji,
                        maxQuantity: edited.maxQuantity,
                        enabled: edited.enabled,
                        startsAt: start,
                        endsAt: end
                    )
                )
            }

            await load(for: deviceId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(id: String, source: StoreItemSource, for deviceId: String) async {
        do {
            switch source {
            case .regular, .new:
                try await SupabaseClient.shared.deleteStoreItem(id: id)
            case .limited:
                try await SupabaseClient.shared.deleteLimitedStoreItem(id: id)
            }
            await load(for: deviceId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct StoreItemsEditorView: View {

    @StateObject private var viewModel = StoreItemsEditorViewModel()
    @State private var editingItem: EditableStoreItem?

    let deviceId: String

    var body: some View {
        VStack {
            if viewModel.isLoading {
                ProgressView("Загружаем товары...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = viewModel.errorMessage {
                VStack(spacing: 8) {
                    Text("Ошибка")
                        .font(.headline)
                    Text(error)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.red)
                    Button("Повторить") {
                        Task { await viewModel.load(for: deviceId) }
                    }
                    .padding(.top, 8)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(viewModel.items) { item in
                        StoreItemRowView(item: item)
                            .contentShape(Rectangle())
                            .onTapGesture { editingItem = item }
                    }
                    .onDelete { indexSet in
                        for index in indexSet {
                            let it = viewModel.items[index]
                            Task { await viewModel.delete(id: it.id, source: it.source, for: deviceId) }
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    editingItem = EditableStoreItem(newId: UUID().uuidString, deviceId: deviceId)
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await viewModel.load(for: deviceId) }
        .onChange(of: deviceId) { _, newId in
            Task { await viewModel.load(for: newId) }
        }
        .sheet(item: $editingItem) { item in
            StoreItemEditSheet(
                item: item,
                onSave: { updated in
                    Task { await viewModel.save(item: updated, for: deviceId) }
                }
            )
        }
    }
}

private struct StoreItemRowView: View {
    let item: EditableStoreItem

    private var titleText: String {
        item.title.isEmpty ? "(без названия)" : item.title
    }

    private var priceText: String {
        "\(item.priceHearts) ❤️"
    }

    private var limitText: String? {
        guard item.isLimited else { return nil }
        return remainingTimeText(startsAt: item.startsAt, endsAt: item.endsAt)
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(item.emoji)
                .font(.largeTitle)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(titleText)
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    if item.isLimited {
                        Text("LIMIT")
                            .font(.caption2)
                            .padding(4)
                            .background(Color.orange.opacity(0.15))
                            .cornerRadius(6)
                    }
                }

                Text(priceText)
                    .font(.caption)
                    .foregroundColor(.secondary)

                if let maxQ = item.maxQuantity {
                    Text("Макс. покупок: \(maxQ)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                if let desc = item.description, !desc.isEmpty {
                    Text(desc)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                if let text = limitText {
                    Text(text)
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
            }

            Spacer()

            if !item.enabled {
                Text("выключен")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - Редактор товара (минимальный, чтобы починить сборку)

struct StoreItemEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State var item: EditableStoreItem
    var onSave: (EditableStoreItem) -> Void

    @State private var isLimited: Bool = false
    @State private var startsAt: Date = Date()
    @State private var endsAt: Date = Date().addingTimeInterval(3600)

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Основное")) {
                    TextField("Название", text: $item.title)
                    TextField("Описание", text: Binding($item.description, replacingNilWith: ""))
                    HStack {
                        Text("Цена")
                        Spacer()
                        HStack(spacing: 6) {
                            TextField(
                                "0",
                                text: Binding(
                                    get: {
                                        // показываем пустую строку, если 0 — удобнее стирать
                                        item.priceHearts == 0 ? "" : String(item.priceHearts)
                                    },
                                    set: { newValue in
                                        // оставляем только цифры
                                        let digits = newValue.filter { $0.isNumber }
                                        // преобразуем в Int и ограничиваем диапазон
                                        let value = min(10_000, max(0, Int(digits) ?? 0))
                                        item.priceHearts = value
                                    }
                                )
                            )
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(minWidth: 60)

                            Text("❤️")
                        }
                        .frame(width: 140, alignment: .trailing)
                    }
                    TextField("Эмодзи", text: $item.emoji)
                    HStack {
                        Text("Макс. покупок")
                        Spacer()
                        Stepper(
                            value: Binding($item.maxQuantity, replacingNilWith: 0),
                            in: 0...1_000
                        ) {
                            if let q = item.maxQuantity {
                                Text("\(q)")
                            } else {
                                Text("без лимита")
                            }
                        }
                    }
                    Toggle("Включён", isOn: $item.enabled)
                }

                Section(header: Text("Лимит по времени")) {
                    Toggle("Лимитированный", isOn: $isLimited)
                    if isLimited {
                        DatePicker("Начало", selection: $startsAt, displayedComponents: [.date, .hourAndMinute])
                        DatePicker("Конец", selection: $endsAt, in: startsAt..., displayedComponents: [.date, .hourAndMinute])
                    }
                }
            }
            .navigationTitle("Товар")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отменить") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        item.isLimited = isLimited
                        if isLimited {
                            item.startsAt = startsAt
                            item.endsAt = endsAt
                        } else {
                            item.startsAt = nil
                            item.endsAt = nil
                        }
                        onSave(item)
                        dismiss()
                    }
                    .disabled(isLimited && endsAt <= startsAt)
                }
            }
            .onAppear {
                isLimited = item.isLimited
                if let s = item.startsAt { startsAt = s }
                if let e = item.endsAt { endsAt = e }
            }
        }
    }
}

////////////////////////////////////////////////////////////
// MARK: - КОМПЛИМЕНТЫ
////////////////////////////////////////////////////////////

@MainActor
final class ComplimentsEditorViewModel: ObservableObject {
    @Published var compliments: [ComplimentDTO] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    func load(for deviceId: String) async {
        isLoading = true
        errorMessage = nil
        do {
            compliments = try await SupabaseClient.shared.fetchCompliments(for: deviceId)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func save(_ compliment: ComplimentDTO, for deviceId: String) async {
        do {
            var updated = compliment
            updated.deviceId = deviceId
            try await SupabaseClient.shared.saveCompliment(updated)
            await load(for: deviceId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(id: String, for deviceId: String) async {
        do {
            try await SupabaseClient.shared.deleteCompliment(id: id)
            await load(for: deviceId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func bulkCreate(texts: [String], enabled: Bool, for deviceId: String) async {
        for raw in texts {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let clipped = String(trimmed.prefix(40))
            let dto = ComplimentDTO(
                id: UUID().uuidString,
                deviceId: deviceId,
                text: clipped,
                enabled: enabled
            )

            do { try await SupabaseClient.shared.saveCompliment(dto) }
            catch { print("bulkCreate save error:", error) }
        }

        await load(for: deviceId)
    }
}

struct ComplimentsEditorView: View {

    @StateObject private var viewModel = ComplimentsEditorViewModel()
    @State private var editingCompliment: ComplimentDTO?
    @State private var isBulkCreatePresented: Bool = false

    let deviceId: String

    var body: some View {
        VStack {
            if viewModel.isLoading {
                ProgressView("Загружаем комплименты...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = viewModel.errorMessage {
                VStack(spacing: 8) {
                    Text("Ошибка")
                        .font(.headline)
                    Text(error)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                    Button("Повторить") {
                        Task { await viewModel.load(for: deviceId) }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(viewModel.compliments) { c in
                        ComplimentRowView(compliment: c)
                            .contentShape(Rectangle())
                            .onTapGesture { editingCompliment = c }
                    }
                    .onDelete { indexSet in
                        for index in indexSet {
                            let id = viewModel.compliments[index].id
                            Task { await viewModel.delete(id: id, for: deviceId) }
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { isBulkCreatePresented = true } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await viewModel.load(for: deviceId) }
        .onChange(of: deviceId) { _, newId in
            Task { await viewModel.load(for: newId) }
        }
        .sheet(item: $editingCompliment) { compliment in
            ComplimentEditSheet(
                compliment: compliment,
                onSave: { updated in
                    Task { await viewModel.save(updated, for: deviceId) }
                }
            )
        }
        .sheet(isPresented: $isBulkCreatePresented) {
            BulkComplimentsSheet { texts, enabled in
                Task { await viewModel.bulkCreate(texts: texts, enabled: enabled, for: deviceId) }
            }
        }
    }
}

private struct ComplimentRowView: View {
    let compliment: ComplimentDTO

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(compliment.text).font(.subheadline)
                if !compliment.enabled {
                    Text("выключен")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
        }
    }
}

struct ComplimentEditSheet: View {

    @Environment(\.dismiss) private var dismiss
    @State var compliment: ComplimentDTO
    var onSave: (ComplimentDTO) -> Void

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Текст комплимента")) {
                    ZStack(alignment: .bottomTrailing) {
                        TextEditor(
                            text: Binding(
                                get: { String(compliment.text.prefix(40)) },
                                set: { newValue in
                                    compliment.text = String(newValue.prefix(40))
                                }
                            )
                        )
                        .frame(minHeight: 120)
                        .padding(.trailing, 40)

                        Text("\(compliment.text.count)/40")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .padding(8)
                    }
                }
                Section {
                    Toggle("Включён", isOn: $compliment.enabled)
                }
            }
            .navigationTitle("Комплимент")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отменить") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        onSave(compliment)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct BulkComplimentsSheet: View {

    @Environment(\.dismiss) private var dismiss

    @State private var entries: [String] = [""]
    @State private var enabled: Bool = true

    var onSave: (_ texts: [String], _ enabled: Bool) -> Void

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Тексты комплиментов")) {
                    ForEach(entries.indices, id: \.self) { index in
                        HStack(alignment: .center) {
                            Text("\(index + 1).")
                                .foregroundColor(.secondary)

                            ZStack(alignment: .trailing) {
                                TextField(
                                    "Комплимент",
                                    text: Binding(
                                        get: { entries[index] },
                                        set: { newValue in
                                            if newValue.count <= 40 {
                                                entries[index] = newValue
                                            } else {
                                                entries[index] = String(newValue.prefix(40))
                                            }
                                        }
                                    )
                                )
                                .padding(.trailing, 40)

                                Text("\(entries[index].count)/40")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    Button {
                        entries.append("")
                    } label: {
                        Label("Добавить ещё комплимент", systemImage: "plus.circle")
                    }
                }

                Section {
                    Toggle("Включены", isOn: $enabled)
                }
            }
            .navigationTitle("Новые комплименты")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отменить") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        let prepared = entries
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }

                        guard !prepared.isEmpty else { dismiss(); return }
                        onSave(prepared, enabled)
                        dismiss()
                    }
                    .disabled(entries.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                }
            }
        }
    }
}

////////////////////////////////////////////////////////////
// MARK: - Helpers
////////////////////////////////////////////////////////////

/// Красивый текст "через Nд Nч / Nч Nм / Nм" до начала/конца акции.
func remainingTimeText(startsAt: Date?, endsAt: Date?) -> String? {
    guard let ends = endsAt else { return nil }

    let now = Date()
    if now >= ends { return "Серия закончилась" }

    let calendar = Calendar.current

    if let start = startsAt, now < start {
        let comps = calendar.dateComponents([.day, .hour, .minute], from: now, to: start)
        let d = comps.day ?? 0
        let h = comps.hour ?? 0
        let m = comps.minute ?? 0

        if d > 0 { return "Начнётся через \(d)д \(h)ч" }
        if h > 0 { return "Начнётся через \(h)ч \(m)м" }
        return "Начнётся через \(max(m, 1))м"
    }

    let comps = calendar.dateComponents([.day, .hour, .minute], from: now, to: ends)
    let d = comps.day ?? 0
    let h = comps.hour ?? 0
    let m = comps.minute ?? 0

    if d > 0 { return "Закончится через \(d)д \(h)ч" }
    if h > 0 { return "Закончится через \(h)ч \(m)м" }
    return "Закончится через \(max(m, 1))м"
}

////////////////////////////////////////////////////////////
// MARK: - Binding helpers для optional
////////////////////////////////////////////////////////////

extension Binding where Value == String {
    init(_ source: Binding<String?>, replacingNilWith defaultValue: String) {
        self.init(
            get: { source.wrappedValue ?? defaultValue },
            set: { newValue in
                source.wrappedValue = newValue.isEmpty ? nil : newValue
            }
        )
    }
}

extension Binding where Value == Int {
    init(_ source: Binding<Int?>, replacingNilWith defaultValue: Int) {
        self.init(
            get: { source.wrappedValue ?? defaultValue },
            set: { newValue in
                source.wrappedValue = (newValue == defaultValue ? nil : newValue)
            }
        )
    }
}
