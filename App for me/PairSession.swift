import Foundation
import Combine

final class PairSession: ObservableObject {
    @Published var selectedGender: String = "" {
        didSet {
            UserDefaults.standard.set(selectedGender, forKey: "pair_selected_gender")
            print("📍 PairSession: selectedGender = \(selectedGender)")
        }
    }
    
    @Published var pairId: String? {
        didSet {
            UserDefaults.standard.set(pairId, forKey: "pair_id")
            print("📍 PairSession: pairId сохранён = \(pairId ?? "nil")")
        }
    }
    
    @Published var memberId: String? {
        didSet {
            UserDefaults.standard.set(memberId, forKey: "pair_member_id")
            print("📍 PairSession: memberId сохранён = \(memberId ?? "nil")")
        }
    }
    
    @Published var userId: String? {
        didSet {
            UserDefaults.standard.set(userId, forKey: "pair_user_id")
        }
    }
    
    @Published var partnerUserId: String? {
        didSet {
            UserDefaults.standard.set(partnerUserId, forKey: "pair_partner_user_id")
        }
    }
    
    // deviceId партнёра (из таблицы pairs — partner_device_id или owner_device_id)
    @Published var partnerDeviceId: String? {
        didSet {
            UserDefaults.standard.set(partnerDeviceId, forKey: "pair_partner_device_id")
        }
    }
    
    @Published var isConnected: Bool {
        didSet {
            UserDefaults.standard.set(isConnected, forKey: "pair_is_connected")
            print("📍 PairSession: isConnected = \(isConnected)")
        }
    }
    
    @Published var partnerConnected: Bool = false {
        didSet {
            UserDefaults.standard.set(partnerConnected, forKey: "pair_partner_connected")
            print("📍 PairSession: partnerConnected = \(partnerConnected)")
        }
    }
    
    /// isPairComplete = пользователь прошёл регистрацию пары и может войти в приложение
    /// (партнёр может быть ещё не подключён — функционал будет заблокирован через PairStateManager)
    var isPairComplete: Bool {
        isConnected && pairId != nil
    }
    
    init(selectedGender: String = "") {
        self.selectedGender = UserDefaults.standard.string(forKey: "pair_selected_gender") ?? selectedGender
        self.pairId = UserDefaults.standard.string(forKey: "pair_id")
        self.memberId = UserDefaults.standard.string(forKey: "pair_member_id")
        self.userId = UserDefaults.standard.string(forKey: "pair_user_id")
        self.partnerUserId = UserDefaults.standard.string(forKey: "pair_partner_user_id")
        self.partnerDeviceId = UserDefaults.standard.string(forKey: "pair_partner_device_id")
        self.isConnected = UserDefaults.standard.bool(forKey: "pair_is_connected")
        self.partnerConnected = UserDefaults.standard.bool(forKey: "pair_partner_connected")
        print("📍 PairSession: инициализация, pairId = \(pairId ?? "nil"), gender = \(self.selectedGender), isConnected = \(isConnected), partnerConnected = \(partnerConnected)")
    }
    
    /// Полная очистка (для тестирования или выхода)
    func clear() {
        selectedGender = ""
        pairId = nil
        memberId = nil
        userId = nil
        partnerUserId = nil
        partnerDeviceId = nil
        isConnected = false
        partnerConnected = false
        UserDefaults.standard.removeObject(forKey: "pair_selected_gender")
        UserDefaults.standard.removeObject(forKey: "pair_id")
        UserDefaults.standard.removeObject(forKey: "pair_member_id")
        UserDefaults.standard.removeObject(forKey: "pair_user_id")
        UserDefaults.standard.removeObject(forKey: "pair_partner_user_id")
        UserDefaults.standard.removeObject(forKey: "pair_partner_device_id")
        UserDefaults.standard.removeObject(forKey: "pair_is_connected")
        UserDefaults.standard.removeObject(forKey: "pair_partner_connected")
        print("📍 PairSession: очищена")
    }
    
    /// Сброс выбора пола и парных данных (для возврата на выбор пола)
    func resetGenderAndPair() {
        selectedGender = ""
        pairId = nil
        memberId = nil
        userId = nil
        partnerUserId = nil
        partnerDeviceId = nil
        isConnected = false
        partnerConnected = false
        let defaults = UserDefaults.standard
        // Очищаем ВСЕ варианты ключей гендера
        defaults.removeObject(forKey: "pair_selected_gender")
        defaults.removeObject(forKey: "selected_gender")
        // Очищаем данные пары
        defaults.removeObject(forKey: "pair_id")
        defaults.removeObject(forKey: "pair_member_id")
        defaults.removeObject(forKey: "pair_user_id")
        defaults.removeObject(forKey: "pair_partner_user_id")
        defaults.removeObject(forKey: "pair_partner_device_id")
        defaults.removeObject(forKey: "pair_is_connected")
        defaults.removeObject(forKey: "pair_partner_connected")
        defaults.removeObject(forKey: "pair_invite_code")
        // Очищаем auth привязку
        defaults.removeObject(forKey: "auth_user_id_linked")
        defaults.removeObject(forKey: "auth_linked_email")
        defaults.set(false, forKey: "auth_is_linked")
        print("📍 PairSession: сброс пола и пары")
    }
}
