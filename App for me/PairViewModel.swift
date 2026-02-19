import Foundation
import Combine

@MainActor
final class PairViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var pair: PairDTO?
    @Published var error: String?
    @Published var isActivated = false
    
    private var pollingTimer: Timer?
    private let pollInterval: TimeInterval = 2.5  // 2.5 секунды
    
    // MARK: - Create Pair (for owner device)
    
    /// Загрузить или создать пару для парня (owner)
    func loadOrCreatePair(userId: String, deviceId: String, role: String = "boy") async {
        isLoading = true
        error = nil
        
        print("🔗 PairViewModel.loadOrCreatePair: START, role=\(role)")
        
        do {
            // 1. Убедимся что пользователь существует в app_users
            print("   Step 1: upsertAppUser...")
            let appUser = try await PairService.shared.upsertAppUser(
                userId: userId,
                deviceId: deviceId,
                role: role
            )
            print("   ✅ Step 1 OK: app_user создан/обновлен, actualUserId=\(appUser.id)")
            
            // 2. Проверяем есть ли уже пара для этого owner (используем actualUserId!)
            print("   Step 2: fetchPairByOwnerUserId...")
            if let existingPair = try await PairService.shared.fetchPairByOwnerUserId(ownerUserId: appUser.id) {
                print("   ✅ Step 2: найдена существующая пара")
                self.pair = existingPair
                if existingPair.activatedAt != nil {
                    self.isActivated = true
                }
            } else {
                // 3. Создаём новую пару (используем actualUserId!)
                print("   Step 3: createPair...")
                let newPair = try await PairService.shared.createPair(
                    ownerUserId: appUser.id,
                    ownerDeviceId: deviceId,
                    ownerRole: role
                )
                self.pair = newPair
                print("   ✅ Step 3 OK: пара создана, id=\(newPair.id), code=\(newPair.inviteCode ?? "nil")")
                
                // 4. Добавляем owner в pair_members (используем actualUserId!)
                print("   Step 4: addPairMember...")
                try await PairService.shared.addPairMember(
                    pairId: newPair.id,
                    userId: appUser.id
                )
                print("   ✅ Step 4 OK: owner добавлен в pair_members")
                
                // Сохраняем пару в UserDefaults
                UserDefaults.standard.set(newPair.id, forKey: "pair_id")
            }
            
            print("🔗 PairViewModel.loadOrCreatePair: SUCCESS")
            isLoading = false
        } catch {
            self.error = error.localizedDescription
            isLoading = false
            print("❌ PairViewModel.loadOrCreatePair: ERROR - \(error.localizedDescription)")
        }
    }
    
    // MARK: - Join Pair (for partner device)
    
    /// Присоединиться к паре по коду (для партнёра)
    func joinPairByCode(userId: String, deviceId: String, inviteCode: String, role: String = "girl") async {
        isLoading = true
        error = nil
        
        print("🔗 PairViewModel.joinPairByCode: START, code=\(inviteCode), role=\(role)")
        
        do {
            // 1. Убедимся что пользователь существует в app_users
            print("   Step 1: upsertAppUser(role=\(role))...")
            let appUser = try await PairService.shared.upsertAppUser(
                userId: userId,
                deviceId: deviceId,
                role: role
            )
            print("   ✅ Step 1 OK, actualUserId=\(appUser.id)")
            
            // 2. Ищем пару по коду
            print("   Step 2: fetchPairByInviteCode...")
            guard let foundPair = try await PairService.shared.fetchPairByInviteCode(inviteCode: inviteCode) else {
                throw NSError(domain: "PairViewModel", code: -1,
                              userInfo: [NSLocalizedDescriptionKey: "Код приглашения не найден"])
            }
            print("   ✅ Step 2 OK: найдена пара id=\(foundPair.id)")
            
            // ВАЖНО: Проверяем что роли РАЗНЫЕ (однополые пары не поддерживаются)
            // Роли хранятся в app_users таблице, поэтому проверяем через ownerUserId
            if let ownerUserId = foundPair.ownerUserId {
                print("   Step 2.5: Проверяем роли для защиты от однополых пар...")
                if let ownerUser = try await PairService.shared.fetchAppUserById(userId: ownerUserId) {
                    let ownerRole = ownerUser.role
                    if let ownerRole = ownerRole, ownerRole == role {
                        print("   ❌ ОШИБКА: Однополые пары не поддерживаются!")
                        print("   Владелец пары: \(ownerRole), Вы пытаетесь присоединиться как: \(role)")
                        
                        await MainActor.run {
                            self.error = "❌ Однополые пары пока не поддерживаются"
                            isLoading = false
                        }
                        throw NSError(domain: "PairViewModel", code: -1,
                                      userInfo: [NSLocalizedDescriptionKey: "Однополые пары пока не поддерживаются"])
                    }
                    print("   ✅ Step 2.5 OK: роли разные (владелец: \(ownerRole ?? "unknown"), партнер: \(role))")
                }
            }
            
            // 3. Проверяем что partner_user_id ещё не заполнен
            if foundPair.partnerUserId != nil {
                throw NSError(domain: "PairViewModel", code: -1,
                              userInfo: [NSLocalizedDescriptionKey: "Эта пара уже имеет партнёра"])
            }
            
            // 4. Добавляем партнёра в пару (используем actualUserId из app_users!)
            print("   Step 3: joinPair...")
            let updatedPair = try await PairService.shared.joinPair(
                pairId: foundPair.id,
                partnerUserId: appUser.id,
                partnerDeviceId: deviceId,
                partnerRole: role
            )
            self.pair = updatedPair
            print("   ✅ Step 3 OK: партнёр добавлен")
            
            // 5. Добавляем партнёра в pair_members (используем actualUserId!)
            print("   Step 4: addPairMember(partner)...")
            try await PairService.shared.addPairMember(
                pairId: foundPair.id,
                userId: appUser.id
            )
            print("   ✅ Step 4 OK: партнёр добавлен в pair_members")
            
            // Сохраняем пару
            UserDefaults.standard.set(foundPair.id, forKey: "pair_id")
            
            // Проверяем если уже активирована (activated_at должен быть установлен триггером)
            if updatedPair.activatedAt != nil {
                self.isActivated = true
            }
            
            print("🔗 PairViewModel.joinPairByCode: SUCCESS")
            isLoading = false
        } catch {
            self.error = error.localizedDescription
            isLoading = false
            print("❌ PairViewModel.joinPairByCode: ERROR - \(error.localizedDescription)")
        }
    }
    
    // MARK: - Polling
    
    /// Запустить polling активации пары
    func startPollingActivation() {
        guard let pairId = pair?.id else {
            print("⚠️ PairViewModel: pairId не найден, polling не запущен")
            return
        }
        
        print("🔗 PairViewModel.startPollingActivation: начало для pair=\(pairId)")
        stopPollingActivation()
        
        pollingTimer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { [weak self] in
                await self?.checkActivation(pairId: pairId)
            }
        }
    }
    
    /// Проверить активацию пары (публичный для UI)
    func checkActivation(pairId: String) async {
        do {
            if let updatedPair = try await PairService.shared.fetchPairById(pairId: pairId) {
                self.pair = updatedPair
                
                // Пара активирована когда activated_at != nil (триггер установит при заполнении partner_device_id)
                if updatedPair.activatedAt != nil {
                    if !self.isActivated {
                        print("✅ PairViewModel.checkActivation: ПАРА АКТИВИРОВАНА!")
                        self.isActivated = true
                        UserDefaults.standard.set(true, forKey: "pair_activated")
                        stopPollingActivation()
                    }
                }
            }
        } catch {
            print("⚠️ PairViewModel.checkActivation: \(error.localizedDescription)")
        }
    }
    
    /// Остановить polling
    func stopPollingActivation() {
        pollingTimer?.invalidate()
        pollingTimer = nil
        print("🔗 PairViewModel: polling остановлен")
    }
    
    deinit {
        pollingTimer?.invalidate()
    }
}
