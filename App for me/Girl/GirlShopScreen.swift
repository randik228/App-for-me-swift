import SwiftUI
import Combine

// MARK: - ViewModel

final class GirlShopViewModel: ObservableObject {

    @Published var regularItems: [StoreItemDTO] = []
    @Published var limitedItems: [LimitedStoreItemDTO] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var heartsBalance: Int = 0
    @Published var purchaseResult: PurchaseResult? = nil

    enum PurchaseResult: Identifiable {
        case success(String)
        case failure(String)
        var id: String {
            switch self { case .success(let s): return s; case .failure(let s): return s }
        }
    }

    private let deviceId: String

    init(deviceId: String) {
        self.deviceId = deviceId
    }

    var hasLimitedItems: Bool { !limitedItems.isEmpty }

    @MainActor
    func load() async {
        isLoading = true
        errorMessage = nil
        print("🛍 GirlShopViewModel.load: deviceId=\(deviceId)")

        do {
            async let regularTask  = SupabaseClient.shared.fetchStoreItems(for: deviceId)
            async let limitedTask  = SupabaseClient.shared.fetchLimitedStoreItems(for: deviceId)
            async let eventsTask   = SupabaseClient.shared.fetchEvents(limit: 100)

            let (regular, limited, events) = try await (regularTask, limitedTask, eventsTask)

            regularItems = regular.filter { $0.enabled }
            limitedItems = limited.filter { $0.enabled }

            let deviceEvents = events.filter { $0.deviceId == deviceId }
            heartsBalance = deviceEvents.compactMap { $0.lastKnownBalance }.first ?? 0

            print("🛍 loaded: regular=\(regularItems.count), limited=\(limitedItems.count), balance=\(heartsBalance)")
        } catch {
            errorMessage = error.localizedDescription
            print("❌ GirlShopViewModel.load error: \(error)")
        }

        isLoading = false
    }

    @MainActor
    func purchase(title: String, price: Int, itemId: String) async {
        guard heartsBalance >= price else {
            purchaseResult = .failure("Недостаточно ❤️ для покупки «\(title)»")
            return
        }

        let newBalance = heartsBalance - price
        print("🛍 purchase: item=\(title), price=\(price), newBalance=\(newBalance)")

        do {
            try await SupabaseClient.shared.insertEvent(
                deviceId: deviceId,
                eventType: "purchase",
                payload: [
                    "item_id": itemId,
                    "item_title": title,
                    "price_hearts": "\(price)",
                    "new_balance": "\(newBalance)"
                ]
            )
            heartsBalance = newBalance
            purchaseResult = .success("«\(title)» куплено! −\(price) ❤️")
            print("✅ purchase success: \(title)")
        } catch {
            purchaseResult = .failure("Ошибка покупки: \(error.localizedDescription)")
            print("❌ purchase error: \(error)")
        }
    }
}

// MARK: - Экран магазина

struct GirlShopScreen: View {

    @StateObject private var vm: GirlShopViewModel
    @Environment(\.colorScheme) var colorScheme

    private var girlBg: Color {
        colorScheme == .dark
            ? Color(red: 0.12, green: 0.08, blue: 0.18)
            : Color(red: 1.0, green: 0.94, blue: 0.97)
    }

    init() {
        let did = UserDefaults.standard.string(forKey: "deviceId") ?? ""
        self._vm = StateObject(wrappedValue: GirlShopViewModel(deviceId: did))
    }

    var body: some View {
        NavigationView {
            Group {
                if vm.isLoading && vm.regularItems.isEmpty {
                    loadingView
                } else if let err = vm.errorMessage {
                    errorView(err)
                } else {
                    shopContent
                }
            }
            .navigationTitle("Магазин")
            .navigationBarTitleDisplayMode(.large)
            .background(girlBg.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 4) {
                        Text("Баланс: \(vm.heartsBalance)")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(Color(red: 0.5, green: 0.4, blue: 1.0))
                        Text("❤️")
                    }
                }
            }
        }
        .task { await vm.load() }
        .alert(item: $vm.purchaseResult) { result in
            switch result {
            case .success(let msg):
                return Alert(title: Text("Готово! 🎉"), message: Text(msg), dismissButton: .default(Text("Отлично")))
            case .failure(let msg):
                return Alert(title: Text("Не получилось"), message: Text(msg), dismissButton: .cancel(Text("OK")))
            }
        }
    }

    private var shopContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if vm.hasLimitedItems {
                    limitedSection
                }
                regularSection
                Spacer(minLength: 20)
            }
            .padding(.top, 8)
        }
        .background(girlBg.ignoresSafeArea())
        .refreshable { await vm.load() }
    }

    // MARK: - Лимитированные товары

    private var limitedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("⏳ Лимитированные предложения")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
            }
            .padding(.horizontal)

            Text("Доступны только ограниченное время")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(vm.limitedItems) { item in
                        GirlLimitedItemCard(
                            item: item,
                            balance: vm.heartsBalance,
                            onBuy: { Task { await vm.purchase(title: item.title, price: item.priceHearts, itemId: item.id) } }
                        )
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 4)
            }
        }
    }

    // MARK: - Обычные товары

    private var regularSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("🛍 Постоянные товары")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
            }
            .padding(.horizontal)

            if vm.regularItems.isEmpty {
                Text("Товары ещё не добавлены")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            } else {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                    spacing: 12
                ) {
                    ForEach(vm.regularItems) { item in
                        GirlShopItemCard(
                            item: item,
                            balance: vm.heartsBalance,
                            onBuy: { Task { await vm.purchase(title: item.title, price: item.priceHearts, itemId: item.id) } }
                        )
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView().scaleEffect(1.3)
            Text("Загружаем магазин…").font(.subheadline).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorView(_ msg: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 48)).foregroundColor(.orange)
            Text("Ошибка загрузки").font(.headline)
            Text(msg).font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center).padding(.horizontal, 32)
            Button("Повторить") { Task { await vm.load() } }.buttonStyle(.borderedProminent).tint(.purple)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Карточка обычного товара

struct GirlShopItemCard: View {
    let item: StoreItemDTO
    let balance: Int
    let onBuy: () -> Void

    @State private var isBuying = false
    @State private var showConfirm = false

    private var canAfford: Bool { balance >= item.priceHearts }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Text(item.emoji)
                    .font(.system(size: 48))
                    .padding(.top, 16)

                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .foregroundColor(.primary)

                if let desc = item.description, !desc.isEmpty {
                    Text(desc)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity)

            Button {
                showConfirm = true
            } label: {
                HStack(spacing: 6) {
                    if isBuying {
                        ProgressView().scaleEffect(0.7).tint(.white)
                    }
                    Text("Купить за \(item.priceHearts) ❤️")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    canAfford
                        ? LinearGradient(colors: [Color(red: 0.55, green: 0.35, blue: 1.0), Color(red: 0.45, green: 0.25, blue: 0.9)], startPoint: .leading, endPoint: .trailing)
                        : LinearGradient(colors: [Color(.systemGray4), Color(.systemGray4)], startPoint: .leading, endPoint: .trailing)
                )
                .cornerRadius(12)
                .padding([.horizontal, .bottom], 12)
            }
            .disabled(!canAfford || isBuying)
            .confirmationDialog("Купить «\(item.title)»?", isPresented: $showConfirm, titleVisibility: .visible) {
                Button("Купить за \(item.priceHearts) ❤️") {
                    isBuying = true
                    onBuy()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { isBuying = false }
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("У вас \(balance) ❤️. Останется \(balance - item.priceHearts) ❤️")
            }
        }
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.08), radius: 6, x: 0, y: 2)
    }
}

// MARK: - Карточка лимитированного товара

struct GirlLimitedItemCard: View {
    let item: LimitedStoreItemDTO
    let balance: Int
    let onBuy: () -> Void

    @State private var isBuying = false
    @State private var showConfirm = false

    private var canAfford: Bool { balance >= item.priceHearts }

    private var timeLeftText: String? {
        guard let endsAt = item.endsAt else { return nil }
        let diff = endsAt.timeIntervalSince(Date())
        guard diff > 0 else { return "Истёк" }
        let totalHours = Int(diff) / 3600
        let minutes = (Int(diff) % 3600) / 60
        let days = totalHours / 24
        let hours = totalHours % 24
        if days > 0 { return "Закончится через \(days)д \(hours)ч" }
        if totalHours > 0 { return "Закончится через \(totalHours)ч \(minutes)м" }
        return "Закончится через \(minutes) мин."
    }

    private var remainingText: String? {
        guard let qty = item.maxQuantity else { return nil }
        return "Осталось: \(qty)"
    }

    var body: some View {
        VStack(alignment: .center, spacing: 10) {
            Text(item.emoji)
                .font(.system(size: 52))
                .padding(.top, 4)

            Text(item.title)
                .font(.system(size: 14, weight: .bold))
                .multilineTextAlignment(.center)
                .foregroundColor(.primary)

            if let desc = item.description, !desc.isEmpty {
                Text(desc)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            if let timeLeft = timeLeftText {
                Text(timeLeft)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.orange)
            }

            Button {
                showConfirm = true
            } label: {
                HStack(spacing: 4) {
                    if isBuying { ProgressView().scaleEffect(0.7).tint(.white) }
                    Text("Купить за \(item.priceHearts) ❤️")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    canAfford
                        ? LinearGradient(colors: [Color(red: 0.55, green: 0.35, blue: 1.0), Color(red: 0.45, green: 0.25, blue: 0.9)], startPoint: .leading, endPoint: .trailing)
                        : LinearGradient(colors: [Color(.systemGray4), Color(.systemGray4)], startPoint: .leading, endPoint: .trailing)
                )
                .cornerRadius(12)
            }
            .disabled(!canAfford || isBuying)
            .confirmationDialog("Купить «\(item.title)»?", isPresented: $showConfirm, titleVisibility: .visible) {
                Button("Купить за \(item.priceHearts) ❤️") {
                    isBuying = true
                    onBuy()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { isBuying = false }
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("У вас \(balance) ❤️. Останется \(balance - item.priceHearts) ❤️")
            }

            if let remaining = remainingText {
                Text(remaining)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(14)
        .frame(width: 200)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.08), radius: 6, x: 0, y: 2)
    }
}
