import Foundation
import Combine

@MainActor
final class PairViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var pair: PairDTO?
    @Published var error: String?
    @Published var isActivated = false
    
    private var pollingTimer: Timer?
    private let pollInterval: TimeInterval = 2.5
    
    // MARK: - Create Pair (for owner device)
    
    func loadOrCreatePair(userId: String, deviceId: String, role: String = "boy", session: PairSession? = nil) async {
        isLoading = true
        error = nil
        
        print("🔗 PairViewModel.loadOrCreatePair: START, role=\(role)")
        
        do {
            print("   Step 1: upsertAppUser...")
            let appUser = try await PairService.shared.upsertAppUser(
                userId: userId,
                deviceId: deviceId,
                role: role
            )
            print("   ✅ Step 1 OK: actualUserId=\(appUser.id)")
            
            // Сохраняем userId в сессию
            session?.userId = appUser.id
            
            print("   Step 2: fetchPairByOwnerUserId...")
            if let existingPair = try await PairService.shared.fetchPairByOwnerUserId(ownerUserId: appUser.id) {
                print("   ✅ Step 2: найдена существующая пара")
                self.pair = existingPair
                if existingPair.activatedAt != nil {
                    self.isActivated = true
                    // Сохраняем partnerUserId если пара уже активирована
                    if let partnerUid = existingPair.partnerUserId {
                        session?.partnerUserId = partnerUid
                    }
                }
            } else {
                print("   Step 3: createPair...")
                let newPair = try await PairService.shared.createPair(
                    ownerUserId: appUser.id,
                    ownerDeviceId: deviceId,
                    ownerRole: role
                )
                self.pair = newPair
                print("   ✅ Step 3 OK: пара создана, id=\(newPair.id), code=\(newPair.inviteCode ?? "nil")")
                
                print("   Step 4: addPairMember...")
                try await PairService.shared.addPairMember(
                    pairId: newPair.id,
                    userId: appUser.id
                )
                print("   ✅ Step 4 OK: owner добавлен в pair_members")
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
    
    func joinPairByCode(userId: String, deviceId: String, inviteCode: String, role: String = "girl", session: PairSession? = nil) async {
        isLoading = true
        error = nil
        
        print("🔗 PairViewModel.joinPairByCode: START, code=\(inviteCode), role=\(role)")
        
        do {
            print("   Step 1: upsertAppUser(role=\(role))...")
            let appUser = try await PairService.shared.upsertAppUser(
                userId: userId,
                deviceId: deviceId,
                role: role
            )
            print("   ✅ Step 1 OK, actualUserId=\(appUser.id)")
            
            // Сохраняем userId в сессию
            session?.userId = appUser.id
            
            print("   Step 2: fetchPairByInviteCode...")
            guard let foundPair = try await PairService.shared.fetchPairByInviteCode(inviteCode: inviteCode) else {
                throw NSError(domain: "PairViewModel", code: -1,
                              userInfo: [NSLocalizedDescriptionKey: "Код приглашения не найден"])
            }
            print("   ✅ Step 2 OK: найдена пара id=\(foundPair.id)")
            
            // Проверяем роли
            if let ownerUserId = foundPair.ownerUserId {
                print("   Step 2.5: Проверяем роли...")
                if let ownerUser = try await PairService.shared.fetchAppUserById(userId: ownerUserId) {
                    let ownerRole = ownerUser.role
                    if let ownerRole = ownerRole, ownerRole == role {
                        print("   ❌ Однополые пары не поддерживаются!")
                        self.error = "❌ Однополые пары пока не поддерживаются"
                        isLoading = false
                        throw NSError(domain: "PairViewModel", code: -1,
                                      userInfo: [NSLocalizedDescriptionKey: "Однополые пары пока не поддерживаются"])
                    }
                    print("   ✅ Step 2.5 OK: роли разные")
                }
            }
            
            if foundPair.partnerUserId != nil {
                throw NSError(domain: "PairViewModel", code: -1,
                              userInfo: [NSLocalizedDescriptionKey: "Эта пара уже имеет партнёра"])
            }
            
            print("   Step 3: joinPair...")
            let updatedPair = try await PairService.shared.joinPair(
                pairId: foundPair.id,
                partnerUserId: appUser.id,
                partnerDeviceId: deviceId,
                partnerRole: role
            )
            self.pair = updatedPair
            print("   ✅ Step 3 OK: партнёр добавлен")
            
            print("   Step 4: addPairMember(partner)...")
            try await PairService.shared.addPairMember(
                pairId: foundPair.id,
                userId: appUser.id
            )
            print("   ✅ Step 4 OK: партнёр добавлен в pair_members")
            
            UserDefaults.standard.set(foundPair.id, forKey: "pair_id")
            
            // Сохраняем ownerUserId и ownerDeviceId как партнёрские данные
            session?.partnerUserId = foundPair.ownerUserId
            session?.partnerDeviceId = foundPair.ownerDeviceId
            print("📍 PairViewModel.joinPairByCode: partnerDeviceId=\(foundPair.ownerDeviceId ?? "nil")")
            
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
    
    func startPollingActivation(session: PairSession? = nil) {
        guard let pairId = pair?.id else {
            print("⚠️ PairViewModel: pairId не найден, polling не запущен")
            return
        }
        
        print("🔗 PairViewModel.startPollingActivation: начало для pair=\(pairId)")
        stopPollingActivation()
        
        pollingTimer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { [weak self] in
                await self?.checkActivation(pairId: pairId, session: session)
            }
        }
    }
    
    func checkActivation(pairId: String, session: PairSession? = nil) async {
        do {
            if let updatedPair = try await PairService.shared.fetchPairById(pairId: pairId) {
                self.pair = updatedPair
                
                if updatedPair.activatedAt != nil {
                    if !self.isActivated {
                        print("✅ PairViewModel.checkActivation: ПАРА АКТИВИРОВАНА!")
                        self.isActivated = true
                        UserDefaults.standard.set(true, forKey: "pair_activated")
                        
                        // Сохраняем partnerUserId и partnerDeviceId в сессию
                        if let partnerUid = updatedPair.partnerUserId {
                            session?.partnerUserId = partnerUid
                        }
                        let myDeviceId = UserDefaults.standard.string(forKey: "deviceId") ?? ""
                        if updatedPair.ownerDeviceId == myDeviceId {
                            session?.partnerDeviceId = updatedPair.partnerDeviceId
                        } else {
                            session?.partnerDeviceId = updatedPair.ownerDeviceId
                        }
                        print("📍 PairViewModel.checkActivation: partnerDeviceId=\(session?.partnerDeviceId ?? "nil")")
                        
                        stopPollingActivation()
                    }
                }
            }
        } catch {
            print("⚠️ PairViewModel.checkActivation: \(error.localizedDescription)")
        }
    }
    
    func stopPollingActivation() {
        pollingTimer?.invalidate()
        pollingTimer = nil
        print("🔗 PairViewModel: polling остановлен")
    }
    
    deinit {
        pollingTimer?.invalidate()
    }
}
