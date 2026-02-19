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
    
    /// Полная пара = оба партнера подключены
    var isPairComplete: Bool {
        isConnected && partnerConnected
    }
    
    init(selectedGender: String = "") {
        self.selectedGender = UserDefaults.standard.string(forKey: "pair_selected_gender") ?? selectedGender
        self.pairId = UserDefaults.standard.string(forKey: "pair_id")
        self.memberId = UserDefaults.standard.string(forKey: "pair_member_id")
        self.isConnected = UserDefaults.standard.bool(forKey: "pair_is_connected")
        self.partnerConnected = UserDefaults.standard.bool(forKey: "pair_partner_connected")
        print("📍 PairSession: инициализация, pairId = \(pairId ?? "nil"), gender = \(self.selectedGender), isConnected = \(isConnected), partnerConnected = \(partnerConnected)")
    }
    
    /// Полная очистка (для тестирования или выхода)
    func clear() {
        selectedGender = ""
        pairId = nil
        memberId = nil
        isConnected = false
        partnerConnected = false
        UserDefaults.standard.removeObject(forKey: "pair_selected_gender")
        UserDefaults.standard.removeObject(forKey: "pair_id")
        UserDefaults.standard.removeObject(forKey: "pair_member_id")
        UserDefaults.standard.removeObject(forKey: "pair_is_connected")
        UserDefaults.standard.removeObject(forKey: "pair_partner_connected")
        print("📍 PairSession: очищена")
    }
    
    /// Сброс выбора пола и парных данных (для возврата на выбор пола)
    func resetGenderAndPair() {
        selectedGender = ""
        pairId = nil
        memberId = nil
        isConnected = false
        partnerConnected = false
        UserDefaults.standard.removeObject(forKey: "pair_selected_gender")
        UserDefaults.standard.removeObject(forKey: "pair_id")
        UserDefaults.standard.removeObject(forKey: "pair_member_id")
        UserDefaults.standard.removeObject(forKey: "pair_is_connected")
        UserDefaults.standard.removeObject(forKey: "pair_partner_connected")
        print("📍 PairSession: сброс пола и пары")
    }
}

