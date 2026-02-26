import Foundation
import Combine

// MARK: - PairStateManager
// Центральный менеджер состояния пары. Передаётся через @EnvironmentObject.

final class PairStateManager: ObservableObject {

    static let shared = PairStateManager()

    // MARK: - Published State

    @Published var isPairActive: Bool = false      // partner подключён
    @Published var inviteCode: String? = nil
    @Published var currentPair: PairWithDateDTO? = nil
    @Published var showFillProfilePrompt: Bool = false  // 1 раз после активации

    @Published var myProfile: UserProfileDTO? = nil
    @Published var partnerProfile: UserProfileDTO? = nil
    @Published var partnerUserId: String? = nil

    @Published var isLoading: Bool = false
    @Published var error: String? = nil

    // MARK: - Private

    private var pollingTask: Task<Void, Never>?
    private var pairId: String? { UserDefaults.standard.string(forKey: "pair_id") }
    private var myUserId: String? { UserDefaults.standard.string(forKey: "pair_user_id") }

    // UserDefaults key — показывали ли уже промпт заполнения профиля
    private let profilePromptShownKey = "profile_prompt_shown"

    // MARK: - Init

    private init() {
        // Восстанавливаем состояние из UserDefaults
        // isPairActive = partnerConnected (партнёр подключён)
        isPairActive = UserDefaults.standard.bool(forKey: "pair_partner_connected")
        inviteCode   = UserDefaults.standard.string(forKey: "pair_invite_code")
    }

    // MARK: - Load

    @MainActor
    func load() async {
        guard let pairId, let myUserId else {
            print("⚠️ PairStateManager.load: нет pairId или myUserId")
            return
        }
        print("🔄 PairStateManager.load: pairId=\(pairId), myUserId=\(myUserId)")
        isLoading = true
        defer { isLoading = false }

        do {
            // 1) Загружаем пару
            if let pair = try await ProfileService.shared.fetchPairWithDate(pairId: pairId) {
                currentPair = pair
                inviteCode  = pair.inviteCode
                UserDefaults.standard.set(pair.inviteCode, forKey: "pair_invite_code")

                let wasActive = isPairActive
                isPairActive = pair.partnerUserId != nil || pair.activatedAt != nil
                UserDefaults.standard.set(isPairActive, forKey: "pair_partner_connected")

                // Определяем кто я по userId (UUID — надёжное совпадение)
                let myUserId = UserDefaults.standard.string(forKey: "pair_user_id") ?? ""
                print("📍 PairStateManager.load: myUserId=\(myUserId)")
                print("📍 PairStateManager.load: ownerUserId=\(pair.ownerUserId ?? "nil") ownerDevice=\(pair.ownerDeviceId ?? "nil")")
                print("📍 PairStateManager.load: partnerUserId=\(pair.partnerUserId ?? "nil") partnerDevice=\(pair.partnerDeviceId ?? "nil")")

                let iAmOwner = !myUserId.isEmpty && pair.ownerUserId?.lowercased() == myUserId.lowercased()
                let iAmPartner = !myUserId.isEmpty && pair.partnerUserId?.lowercased() == myUserId.lowercased()

                let myDeviceIdInPair: String
                let partnerDeviceIdInPair: String

                if iAmOwner {
                    myDeviceIdInPair = pair.ownerDeviceId ?? ""
                    partnerDeviceIdInPair = pair.partnerDeviceId ?? ""
                } else if iAmPartner {
                    myDeviceIdInPair = pair.partnerDeviceId ?? ""
                    partnerDeviceIdInPair = pair.ownerDeviceId ?? ""
                } else {
                    // userId не совпал — оставляем как есть (не перезаписываем)
                    print("⚠️ PairStateManager.load: не удалось определить роль по userId")
                    myDeviceIdInPair = ""
                    partnerDeviceIdInPair = ""
                }

                if !myDeviceIdInPair.isEmpty {
                    UserDefaults.standard.set(myDeviceIdInPair, forKey: "pair_my_device_id")
                    print("📍 PairStateManager: myEventDeviceId=\(myDeviceIdInPair)")
                }
                if !partnerDeviceIdInPair.isEmpty {
                    UserDefaults.standard.set(partnerDeviceIdInPair, forKey: "pair_partner_device_id")
                    print("📍 PairStateManager: partnerDeviceId=\(partnerDeviceIdInPair)")
                }

                NotificationCenter.default.post(name: .partnerDeviceIdUpdated, object: nil)

                // Показываем промпт заполнения профиля один раз
                // Показываем каждый раз когда пара активна и промпт ещё не был показан
                if isPairActive {
                    let shown = UserDefaults.standard.bool(forKey: profilePromptShownKey)
                    if !shown {
                        print("📣 PairStateManager: показываем промпт заполнения профиля")
                        showFillProfilePrompt = true
                    }
                }
            }

            // 2) Загружаем мой профиль
            myProfile = try await ProfileService.shared.fetchMyProfile(userId: myUserId)

            // 3) Загружаем партнёра
            if isPairActive {
                if let pid = try await ProfileService.shared.fetchPartnerUserId(pairId: pairId, myUserId: myUserId) {
                    partnerUserId = pid
                    partnerProfile = try await ProfileService.shared.fetchProfile(userId: pid)
                }
            }

            print("✅ PairStateManager.load: isPairActive=\(isPairActive), invite=\(inviteCode ?? "nil")")
        } catch {
            self.error = error.localizedDescription
            print("❌ PairStateManager.load: \(error)")
        }
    }

    // MARK: - Polling (пока партнёр не подключился)

    func startPolling() {
        guard !isPairActive else { return }
        stopPolling()
        print("🔁 PairStateManager: запуск polling")
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000) // 4 сек
                guard !Task.isCancelled else { break }
                await self?.checkActivation()
                if self?.isPairActive == true { break }
            }
        }
    }

    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    @MainActor
    private func checkActivation() async {
        guard let pairId else { return }
        do {
            if let pair = try await ProfileService.shared.fetchPairWithDate(pairId: pairId) {
                currentPair = pair
                let active = pair.partnerUserId != nil || pair.activatedAt != nil
                if active && !isPairActive {
                    isPairActive = true
                    UserDefaults.standard.set(true, forKey: "pair_partner_connected")

                    // Определяем роль по userId
                    let myUserId = UserDefaults.standard.string(forKey: "pair_user_id") ?? ""
                    let iAmOwner = !myUserId.isEmpty && pair.ownerUserId?.lowercased() == myUserId.lowercased()
                    if iAmOwner {
                        if let pdid = pair.partnerDeviceId, !pdid.isEmpty {
                            UserDefaults.standard.set(pdid, forKey: "pair_partner_device_id")
                        }
                        if let mdid = pair.ownerDeviceId, !mdid.isEmpty {
                            UserDefaults.standard.set(mdid, forKey: "pair_my_device_id")
                        }
                    } else {
                        if let odid = pair.ownerDeviceId, !odid.isEmpty {
                            UserDefaults.standard.set(odid, forKey: "pair_partner_device_id")
                        }
                        if let pdid = pair.partnerDeviceId, !pdid.isEmpty {
                            UserDefaults.standard.set(pdid, forKey: "pair_my_device_id")
                        }
                    }
                    NotificationCenter.default.post(name: .partnerDeviceIdUpdated, object: nil)
                    stopPolling()
                    // Загружаем профили
                    await load()
                    print("✅ PairStateManager: пара активирована!")
                }
            }
        } catch {
            print("⚠️ PairStateManager.checkActivation: \(error)")
        }
    }

    // MARK: - Profile prompt

    func dismissProfilePrompt(fillNow: Bool) {
        showFillProfilePrompt = false
        UserDefaults.standard.set(true, forKey: profilePromptShownKey)
        if fillNow {
            // Флаг открытия экрана профиля
            NotificationCenter.default.post(name: .openProfileScreen, object: nil)
        }
    }

    // MARK: - Save my profile

    @MainActor
    func saveMyProfile(displayName: String?, birthDate: String?, about: String?, relationshipStartDate: Date?) async {
        guard let myUserId else { return }
        let pairId = self.pairId

        isLoading = true
        defer { isLoading = false }

        do {
            var profile = myProfile ?? UserProfileDTO(
                userId: myUserId, pairId: pairId,
                displayName: nil, birthDate: nil,
                about: nil, avatarUrl: nil,
                createdAt: nil, updatedAt: nil
            )
            profile = UserProfileDTO(
                userId: myUserId,
                pairId: pairId ?? profile.pairId,
                displayName: displayName,
                birthDate: birthDate,
                about: about,
                avatarUrl: profile.avatarUrl,
                createdAt: profile.createdAt,
                updatedAt: profile.updatedAt
            )
            myProfile = try await ProfileService.shared.upsertMyProfile(profile)

            // Обновляем дату начала отношений в pairs
            if let date = relationshipStartDate, let pid = pairId {
                try await ProfileService.shared.updateRelationshipStartDate(pairId: pid, date: date)
                // Обновляем локально
                if var pair = currentPair {
                    let df = DateFormatter()
                    df.dateFormat = "yyyy-MM-dd"
                    let _ = PairWithDateDTO(
                        id: pair.id,
                        inviteCode: pair.inviteCode,
                        ownerUserId: pair.ownerUserId,
                        ownerDeviceId: pair.ownerDeviceId,
                        partnerUserId: pair.partnerUserId,
                        partnerDeviceId: pair.partnerDeviceId,
                        activatedAt: pair.activatedAt,
                        createdAt: pair.createdAt,
                        relationshipStartDate: df.string(from: date)
                    )
                }
                currentPair = try await ProfileService.shared.fetchPairWithDate(pairId: pid)
            }
            print("✅ PairStateManager.saveMyProfile: OK")
        } catch {
            self.error = error.localizedDescription
            print("❌ PairStateManager.saveMyProfile: \(error)")
        }
    }

    // MARK: - Days Together

    var daysTogether: Int {
        // Приоритет: relationship_start_date > activated_at > 0
        let cal = Calendar.current
        if let dateStr = currentPair?.relationshipStartDate {
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            df.locale = Locale(identifier: "en_US_POSIX")
            if let date = df.date(from: dateStr) {
                return cal.dateComponents([.day], from: date, to: Date()).day ?? 0
            }
        }
        if let activatedAt = currentPair?.activatedAt {
            return cal.dateComponents([.day], from: activatedAt, to: Date()).day ?? 0
        }
        return 0
    }

    var relationshipStartDate: Date? {
        guard let dateStr = currentPair?.relationshipStartDate else { return nil }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        return df.date(from: dateStr)
    }
}

// MARK: - Notification

extension Notification.Name {
    static let openProfileScreen = Notification.Name("openProfileScreen")
    static let partnerDeviceIdUpdated = Notification.Name("partnerDeviceIdUpdated")
}
