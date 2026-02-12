import SwiftUI
import PhotosUI
import Combine

// MARK: - DTO модели под ваши таблицы

struct AchievementPhotoDTO: Identifiable, Codable, Equatable {
    var id: String
    var deviceId: String
    var path: String
    var title: String?
    var enabled: Bool
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case deviceId = "device_id"
        case path
        case title
        case enabled
        case createdAt = "created_at"
    }
}

struct AchievementDTO: Identifiable, Codable, Equatable {
    var id: String
    var deviceId: String

    var title: String
    var description: String?
    var enabled: Bool

    var unlockDays: Int
    var photoPaths: [String]

    var createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case deviceId = "device_id"
        case title
        case description
        case enabled
        case unlockDays = "unlock_days"
        case photoPaths = "photo_paths"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

// MARK: - ViewModel

@MainActor
final class AchievementsViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var errorMessage: String?

    @Published var achievements: [AchievementDTO] = []
    @Published var photos: [AchievementPhotoDTO] = []

    func load(deviceId: String) async {
        isLoading = true
        errorMessage = nil
        do {
            async let a: [AchievementDTO] = SupabaseClient.shared.fetchAchievements(for: deviceId)
            async let p: [AchievementPhotoDTO] = SupabaseClient.shared.fetchAchievementPhotos(for: deviceId)
            let (loadedA, loadedP) = try await (a, p)
            self.achievements = loadedA.sorted { $0.unlockDays < $1.unlockDays }
            self.photos = loadedP.sorted { $0.createdAt < $1.createdAt }
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func save(_ achievement: AchievementDTO) async {
        isLoading = true
        errorMessage = nil
        do {
            try await SupabaseClient.shared.saveAchievement(achievement)
            // Перезагружаем и isLoading сбросится в конце load()
            await load(deviceId: achievement.deviceId)
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    func delete(achievementId: String, deviceId: String) async {
        isLoading = true
        errorMessage = nil
        do {
            try await SupabaseClient.shared.deleteAchievement(id: achievementId)
            // Перезагружаем и isLoading сбросится в конце load()
            await load(deviceId: deviceId)
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    func uploadPhoto(data: Data, fileName: String, deviceId: String, title: String? = nil) async {
        isLoading = true
        errorMessage = nil
        do {
            // Сначала загружаем полное фото
            let path = try await SupabaseClient.shared.uploadAchievementImage(data: data, fileName: fileName, deviceId: deviceId)
            
            // Создаём миниатюру (200x200) для быстрого предпросмотра
            let thumbnailFileName = "thumb_" + fileName
            let thumbnailData = createThumbnail(from: data, size: CGSize(width: 200, height: 200))
            let thumbnailPath = try await SupabaseClient.shared.uploadAchievementImage(
                data: thumbnailData,
                fileName: thumbnailFileName,
                deviceId: deviceId
            )
            
            let photo = AchievementPhotoDTO(
                id: UUID().uuidString,
                deviceId: deviceId,
                path: path,
                title: title,
                enabled: true,
                createdAt: Date()
            )
            try await SupabaseClient.shared.saveAchievementPhoto(photo)
            // Перезагружаем и isLoading сбросится в конце load()
            await load(deviceId: deviceId)
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }
    
    private func createThumbnail(from imageData: Data, size: CGSize) -> Data {
        guard let uiImage = UIImage(data: imageData) else { return imageData }
        
        UIGraphicsBeginImageContextWithOptions(size, false, 1.0)
        uiImage.draw(in: CGRect(origin: .zero, size: size))
        let thumbnailImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        
        if let thumbnailImage = thumbnailImage,
           let jpegData = thumbnailImage.jpegData(compressionQuality: 0.7) {
            return jpegData
        }
        return imageData
    }

    func deletePhoto(photoId: String, deviceId: String) async {
        isLoading = true
        errorMessage = nil
        do {
            try await SupabaseClient.shared.deleteAchievementPhoto(id: photoId)
            // Перезагружаем после удаления
            await load(deviceId: deviceId)
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    func deletePhotosForAchievement(photoPaths: [String], deviceId: String) async {
        errorMessage = nil
        do {
            // Удаляем каждое фото из базы по пути
            for photoPath in photoPaths {
                // Ищем фото по пути и удаляем его
                let photoToDelete = photos.first { $0.path == photoPath }
                if let photo = photoToDelete {
                    try await SupabaseClient.shared.deleteAchievementPhoto(id: photo.id)
                }
            }
            // Перезагружаем после удаления фото
            await load(deviceId: deviceId)
        } catch {
            errorMessage = error.localizedDescription
            print("❌ Ошибка при удалении фото: \(error.localizedDescription)")
        }
    }

    func publicURL(for path: String) -> URL? {
        SupabaseClient.shared.publicURLForAchievementImage(path: path)
    }
}

// MARK: - Экран "Достижения"

struct AchievementsScreen: View {

    @EnvironmentObject var eventsViewModel: EventsViewModel
    @StateObject private var viewModel = AchievementsViewModel()

    @State private var selectedDeviceId: String? = nil
    @State private var editingAchievement: AchievementDTO?

    private var effectiveDeviceId: String? {
        selectedDeviceId ?? eventsViewModel.trackedDeviceId ?? eventsViewModel.allDeviceIds.first
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                devicePicker

                Group {
                    if viewModel.isLoading {
                        ProgressView("Загружаем достижения...")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let error = viewModel.errorMessage {
                        VStack(spacing: 8) {
                            Text("Ошибка").font(.headline)
                            Text(error)
                                .font(.footnote)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                            Button("Повторить") {
                                if let dev = effectiveDeviceId {
                                    Task { await viewModel.load(deviceId: dev) }
                                }
                            }
                            .padding(.top, 6)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        achievementsList
                    }
                }
            }
            .navigationTitle("Достижения")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        if viewModel.isLoading {
                            ProgressView()
                        }
                        Button {
                            if let dev = effectiveDeviceId {
                                let new = AchievementDTO(
                                    id: UUID().uuidString,
                                    deviceId: dev,
                                    title: "",
                                    description: nil,
                                    enabled: true,
                                    unlockDays: 0,
                                    photoPaths: [],
                                    createdAt: Date(),
                                    updatedAt: Date()
                                )
                                editingAchievement = new
                            }
                        } label: {
                            Image(systemName: "plus")
                        }
                        .disabled(effectiveDeviceId == nil)

                        Button {
                            if let dev = effectiveDeviceId {
                                Task { await viewModel.load(deviceId: dev) }
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(effectiveDeviceId == nil)
                    }
                }
            }
            .task {
                if let dev = effectiveDeviceId {
                    await viewModel.load(deviceId: dev)
                }
            }
            .onChange(of: selectedDeviceId) { _, newId in
                if let dev = newId {
                    Task { await viewModel.load(deviceId: dev) }
                }
            }
            .sheet(item: $editingAchievement) { ach in
                AchievementEditSheet(
                    achievement: ach,
                    allPhotos: viewModel.photos,
                    viewModel: viewModel,
                    publicURL: { path in viewModel.publicURL(for: path) },
                    onUploadPhoto: { data, fileName in
                        Task { await viewModel.uploadPhoto(data: data, fileName: fileName, deviceId: ach.deviceId) }
                    },
                    onSave: { updated in
                        Task { await viewModel.save(updated) }
                    },
                    onDelete: {
                        Task {
                            // Удаляем фото из базы перед удалением достижения
                            await viewModel.deletePhotosForAchievement(photoPaths: ach.photoPaths, deviceId: ach.deviceId)
                            // Потом удаляем само достижение
                            await viewModel.delete(achievementId: ach.id, deviceId: ach.deviceId)
                        }
                    }
                )
            }
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var devicePicker: some View {
        if eventsViewModel.allDeviceIds.isEmpty {
            Text("Пока нет устройств.\nОткрой её приложение, чтобы появились события и устройства.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding()
        } else {
            Picker(
                "Устройство",
                selection: Binding(
                    get: { effectiveDeviceId ?? eventsViewModel.allDeviceIds.first ?? "" },
                    set: { newValue in selectedDeviceId = newValue }
                )
            ) {
                ForEach(eventsViewModel.allDeviceIds, id: \.self) { id in
                    Text(eventsViewModel.deviceName(for: id)).tag(id)
                }
            }
            .pickerStyle(.menu)
            .padding([.horizontal, .top])
        }
    }

    @ViewBuilder
    private var achievementsList: some View {
        if let dev = effectiveDeviceId {
            List {
                ForEach(viewModel.achievements.filter { $0.deviceId == dev }, id: \.id) { a in
                    AchievementRowView(
                        achievement: a,
                        previewURL: a.photoPaths.first.flatMap { getThumbnailPreviewURL(for: $0, publicURL: viewModel.publicURL) }
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { editingAchievement = a }
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        let a = viewModel.achievements.filter { $0.deviceId == dev }[index]
                        Task { await viewModel.delete(achievementId: a.id, deviceId: dev) }
                    }
                }
            }
        } else {
            Text("Нет выбранного устройства.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    
    private func getThumbnailPreviewURL(for fullPath: String, publicURL: (String) -> URL?) -> URL? {
        let components = fullPath.split(separator: "/", maxSplits: 1)
        if components.count == 2 {
            let deviceId = String(components[0])
            let fileName = String(components[1])
            let thumbnailPath = "\(deviceId)/thumb_\(fileName)"
            return publicURL(thumbnailPath)
        }
        return publicURL(fullPath)
    }
}

// MARK: - Элементы UI

private struct AchievementRowView: View {
    let achievement: AchievementDTO
    let previewURL: URL?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(.secondarySystemBackground))
                    .frame(width: 56, height: 56)

                if let url = previewURL {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .empty:
                            ProgressView().frame(width: 56, height: 56)
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                                .frame(width: 56, height: 56)
                                .clipped()
                                .cornerRadius(8)
                        case .failure:
                            Image(systemName: "photo").foregroundColor(.secondary)
                        @unknown default:
                            EmptyView()
                        }
                    }
                } else {
                    Image(systemName: "photo").foregroundColor(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(achievement.title.isEmpty ? "(без названия)" : achievement.title)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    if !achievement.enabled {
                        Text("выключено")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                Text("Цель: \(achievement.unlockDays) дней")
                    .font(.caption)
                    .foregroundColor(.secondary)

                if let desc = achievement.description, !desc.isEmpty {
                    Text(desc)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            if !achievement.photoPaths.isEmpty {
                Text("\(achievement.photoPaths.count)/3 фото")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - Редактор достижения

struct AchievementEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State var achievement: AchievementDTO
    let allPhotos: [AchievementPhotoDTO]
    let viewModel: AchievementsViewModel

    var publicURL: (String) -> URL?
    var onUploadPhoto: (_ data: Data, _ fileName: String) -> Void
    var onSave: (AchievementDTO) -> Void
    var onDelete: () -> Void

    @State private var selectedPhotoPaths: Set<String> = []
    @State private var photosPickerItems: [PhotosPickerItem] = []
    @State private var isDeletingConfirmPresented = false

    private let maxPhotos = 3

    // Async wrapper для onUploadPhoto
    private func onUploadPhotoAsync(_ data: Data, _ fileName: String) async {
        // onUploadPhoto возвращает Void, поэтому просто вызываем и ждём микротаск
        await withCheckedContinuation { continuation in
            onUploadPhoto(data, fileName)
            // Минимальная задержка для завершения асинхронной операции
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                continuation.resume()
            }
        }
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Основное")) {
                    TextField("Название", text: $achievement.title)
                    TextField("Описание", text: Binding($achievement.description, replacingNilWith: ""))
                    Stepper(value: $achievement.unlockDays, in: 0...10_000) {
                        HStack {
                            Text("Цель (дней)")
                            Spacer()
                            Text("\(achievement.unlockDays)")
                                .foregroundColor(.secondary)
                        }
                    }
                    Toggle("Включено", isOn: $achievement.enabled)
                }

                Section(
                    header: Text("Фотографии"),
                    footer: Text("Выберите до \(maxPhotos) фото. Можно загрузить новые.")
                ) {
                    let filteredPhotos = allPhotos.filter { $0.deviceId == achievement.deviceId && $0.enabled }
                    
                    PhotosGridView(
                        photos: filteredPhotos,
                        selectedPaths: $selectedPhotoPaths,
                        maxSelection: maxPhotos,
                        publicURL: publicURL,
                        deviceId: achievement.deviceId,
                        onDeletePhoto: { photoId, photoDeviceId in
                            Task {
                                await viewModel.deletePhoto(photoId: photoId, deviceId: photoDeviceId)
                            }
                        }
                    )

                    PhotosPicker(
                        selection: $photosPickerItems,
                        maxSelectionCount: maxPhotos,
                        matching: .images
                    ) {
                        Label("Загрузить фото", systemImage: "square.and.arrow.up")
                    }
                    .onChange(of: photosPickerItems) { _, items in
                        guard !items.isEmpty else { return }
                        Task {
                            var successCount = 0
                            for item in items.prefix(maxPhotos) {
                                do {
                                    if var data = try await item.loadTransferable(type: Data.self) {
                                        // Сжимаем фото до максимум 1 МБ
                                        data = compressImage(data, maxSizeInMB: 1.0)
                                        let fileName = "ach_\(UUID().uuidString).jpg"
                                        // ⚠️ Ждём завершения upload перед переходом к следующему
                                        await onUploadPhotoAsync(data, fileName)
                                        successCount += 1
                                    }
                                } catch {
                                    print("❌ Ошибка загрузки фото: \(error.localizedDescription)")
                                    // Продолжаем со следующего фото
                                }
                            }
                            if successCount > 0 {
                                print("✅ Загружено фото: \(successCount)")
                            }
                            photosPickerItems.removeAll()
                        }
                    }

                    HStack {
                        Text("Выбрано:")
                        Spacer()
                        Text("\(selectedPhotoPaths.count)/\(maxPhotos)")
                            .foregroundColor(selectedPhotoPaths.count > maxPhotos ? .red : .secondary)
                    }
                }
            }
            .navigationTitle("Достижение")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отменить") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button(role: .destructive) {
                        isDeletingConfirmPresented = true
                    } label: {
                        Image(systemName: "trash")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        achievement.photoPaths = Array(selectedPhotoPaths.prefix(maxPhotos))
                        onSave(achievement)
                        dismiss()
                    }
                    .disabled(achievement.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                selectedPhotoPaths = Set(achievement.photoPaths)
            }
            .onChange(of: allPhotos) { _, _ in
                // Когда добавляют новое фото, автоматически выбираем его
                let availablePaths = Set(allPhotos
                    .filter { $0.deviceId == achievement.deviceId && $0.enabled }
                    .map { $0.path }
                )
                
                // Если появились новые пути, добавляем их (до лимита)
                let newPaths = availablePaths.subtracting(selectedPhotoPaths)
                for newPath in newPaths {
                    if selectedPhotoPaths.count < maxPhotos {
                        selectedPhotoPaths.insert(newPath)
                    }
                }
                
                // Если фото были удалены, убираем их из selectedPhotoPaths
                let removedPaths = selectedPhotoPaths.subtracting(availablePaths)
                for removedPath in removedPaths {
                    selectedPhotoPaths.remove(removedPath)
                }
            }
            .confirmationDialog(
                "Удалить достижение?",
                isPresented: $isDeletingConfirmPresented,
                titleVisibility: .visible
            ) {
                Button("Удалить", role: .destructive) {
                    onDelete()
                    dismiss()
                }
                Button("Отмена", role: .cancel) {}
            }
        }
    }
}

// MARK: - Утилиты

private func compressImage(_ imageData: Data, maxSizeInMB: Double) -> Data {
    let maxSizeInBytes = Int(maxSizeInMB * 1024 * 1024)
    
    // Если уже меньше лимита - возвращаем как есть
    guard imageData.count > maxSizeInBytes else { return imageData }
    
    // Конвертируем Data в UIImage
    guard let uiImage = UIImage(data: imageData) else { return imageData }
    
    // Начинаем с качества 0.9 и понижаем до нужного размера
    var quality: CGFloat = 0.9
    var compressedData = uiImage.jpegData(compressionQuality: quality) ?? imageData
    
    // Если это не JPEG, пробуем PNG
    if compressedData.count > maxSizeInBytes {
        quality = 0.7
        compressedData = uiImage.jpegData(compressionQuality: quality) ?? imageData
    }
    
    // Дальше снижаем качество если нужно
    while compressedData.count > maxSizeInBytes && quality > 0.1 {
        quality -= 0.1
        if let newData = uiImage.jpegData(compressionQuality: quality) {
            compressedData = newData
        } else {
            break
        }
    }
    
    // Если совсем не помогает - масштабируем изображение
    if compressedData.count > maxSizeInBytes {
        let newSize = CGSize(
            width: uiImage.size.width * 0.8,
            height: uiImage.size.height * 0.8
        )
        
        UIGraphicsBeginImageContextWithOptions(newSize, false, 1.0)
        uiImage.draw(in: CGRect(origin: .zero, size: newSize))
        let scaledImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        
        if let scaledImage = scaledImage,
           let scaledData = scaledImage.jpegData(compressionQuality: 0.8) {
            compressedData = scaledData
        }
    }
    
    print("📸 Сжатие фото: \(imageData.count / 1024) KB → \(compressedData.count / 1024) KB (лимит: \(maxSizeInBytes / 1024 * 1024 / 1024) MB)")
    return compressedData
}

private struct PhotosGridView: View {
    let photos: [AchievementPhotoDTO]
    @Binding var selectedPaths: Set<String>
    let maxSelection: Int
    var publicURL: (String) -> URL?
    var deviceId: String
    var onDeletePhoto: (String, String) -> Void = { _, _ in }

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(photos, id: \.id) { p in
                PhotoGridItemView(
                    photo: p,
                    isSelected: selectedPaths.contains(p.path),
                    publicURL: publicURL,
                    onToggleSelect: {
                        if selectedPaths.contains(p.path) {
                            selectedPaths.remove(p.path)
                        } else {
                            guard selectedPaths.count < maxSelection else { return }
                            selectedPaths.insert(p.path)
                        }
                    },
                    onDelete: {
                        onDeletePhoto(p.id, deviceId)
                        selectedPaths.remove(p.path)
                    }
                )
            }
        }
        .padding(.vertical, 4)
    }
}

private struct PhotoGridItemView: View {
    let photo: AchievementPhotoDTO
    let isSelected: Bool
    var publicURL: (String) -> URL?
    var onToggleSelect: () -> Void
    var onDelete: () -> Void
    
    @State private var showDeleteConfirm = false

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                // Основное изображение
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(.secondarySystemBackground))

                    // Используем миниатюру для быстрого предпросмотра
                    let thumbnailPath = getThumbnailPath(photo.path)
                    if let url = publicURL(thumbnailPath) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .empty:
                                ProgressView()
                                    .scaleEffect(0.8)
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .clipped()
                            case .failure:
                                Image(systemName: "photo")
                                    .foregroundColor(.secondary)
                            @unknown default:
                                EmptyView()
                            }
                        }
                    } else {
                        Image(systemName: "photo")
                            .foregroundColor(.secondary)
                    }
                }
                .cornerRadius(12)
                .onTapGesture {
                    onToggleSelect()
                }
                .onLongPressGesture {
                    showDeleteConfirm = true
                }
                
                // Галочка если выбрано
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundColor(.accentColor)
                        .background(Color.white, in: Circle())
                        .padding(4)
                }
            }
            .aspectRatio(1, contentMode: .fill)
            
            // Индикатор
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark.square.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.accentColor)
                } else {
                    Image(systemName: "square")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Text("Выбрано")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog(
            "Удалить фото?",
            isPresented: $showDeleteConfirm,
            presenting: photo
        ) { _ in
            Button("Удалить", role: .destructive) {
                onDelete()
            }
            Button("Отмена", role: .cancel) {}
        } message: { _ in
            Text("Это фото будет удалено из базы данных.")
        }
    }
    
    private func getThumbnailPath(_ fullPath: String) -> String {
        let components = fullPath.split(separator: "/", maxSplits: 1)
        if components.count == 2 {
            let deviceId = String(components[0])
            let fileName = String(components[1])
            return "\(deviceId)/thumb_\(fileName)"
        }
        return fullPath
    }
}
