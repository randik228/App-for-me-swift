import SwiftUI
import Supabase

struct PairSetupScreen: View {
    @StateObject private var viewModel = PairViewModel()
    @EnvironmentObject var pairSession: PairSession
    @Environment(\.colorScheme) var colorScheme
    
    @State private var deviceId = ""
    @State private var userId = ""
    @State private var isCopied = false
    @State private var showingCreateFlow = false
    @State private var showingJoinFlow = false
    @State private var joinCode = ""
    @State private var showAnimation = false
    
    var body: some View {
        ZStack {
            LinearGradient(
                gradient: Gradient(colors: colorScheme == .dark ? [
                    Color(red: 0.12, green: 0.08, blue: 0.14),
                    Color(red: 0.10, green: 0.08, blue: 0.16)
                ] : [
                    Color(red: 1.0, green: 0.95, blue: 0.98),
                    Color(red: 0.95, green: 0.90, blue: 0.99)
                ]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            if !showingCreateFlow && !showingJoinFlow && viewModel.pair == nil {
                mainMenuView
            } else if showingCreateFlow {
                createPairFlow
            } else if showingJoinFlow {
                joinPairFlow
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.6)) {
                showAnimation = true
            }
            Task { await initializeDeviceAndUser() }
        }
        .onChange(of: viewModel.isActivated) {
            if viewModel.isActivated, let pair = viewModel.pair {
                pairSession.pairId = pair.id
                pairSession.isConnected = true
                pairSession.partnerConnected = true
                pairSession.userId = userId.isEmpty ? nil : userId
                if let partnerUid = pair.partnerUserId {
                    pairSession.partnerUserId = partnerUid
                }
                // Определяем deviceId партнёра
                let myDeviceId = UserDefaults.standard.string(forKey: "deviceId") ?? ""
                if pair.ownerDeviceId == myDeviceId {
                    pairSession.partnerDeviceId = pair.partnerDeviceId
                } else {
                    pairSession.partnerDeviceId = pair.ownerDeviceId
                }
                print("📍 PairSetupScreen: partnerDeviceId = \(pairSession.partnerDeviceId ?? "nil")")
            }
        }
        .navigationBarHidden(true)
    }
    
    var mainMenuView: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                Text("Подключение пары")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.primary)
                    .opacity(showAnimation ? 1 : 0)
                    .offset(y: showAnimation ? 0 : -20)
                
                Text("Что ты хочешь сделать?")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.secondary)
                    .opacity(showAnimation ? 1 : 0)
                    .offset(y: showAnimation ? 0 : -20)
            }
            .animation(.easeOut(duration: 0.6), value: showAnimation)
            .padding(.vertical, 30)
            
            Spacer()
            
            VStack(spacing: 16) {
                PairActionButton(
                    icon: "plus.circle.fill",
                    title: "Создать пару",
                    subtitle: "Генерируем код приглашения",
                    backgroundColor: Color(red: 0.2, green: 0.5, blue: 1.0),
                    isAnimated: showAnimation,
                    delay: 0.1,
                    action: { withAnimation { showingCreateFlow = true; createPair() } }
                )
                
                PairActionButton(
                    icon: "link.circle.fill",
                    title: "Присоединиться",
                    subtitle: "Введи код партнёра",
                    backgroundColor: Color(red: 1.0, green: 0.2, blue: 0.6),
                    isAnimated: showAnimation,
                    delay: 0.2,
                    action: { withAnimation { showingJoinFlow = true } }
                )
            }
            .padding(.horizontal, 20)
            
            Button(action: {
                withAnimation(.easeInOut(duration: 0.3)) {
                    pairSession.resetGenderAndPair()
                }
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.uturn.left")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Выбрать другой пол")
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundColor(.gray)
                .background(Color.gray.opacity(0.1))
                .cornerRadius(10)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }
    
    var createPairFlow: some View {
        VStack(spacing: 0) {
            // Навбар
            HStack {
                Button(action: { Task { await deletePairAndReturn() } }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.blue)
                }
                Spacer()
                Text("Создание пары").font(.system(size: 18, weight: .semibold))
                Spacer()
                Color.clear.frame(width: 20)
            }
            .padding(16)

            Spacer()

            // Контент — статичный, не скроллируется
            VStack(spacing: 20) {
                if viewModel.isLoading {
                    VStack(spacing: 16) {
                        ProgressView().tint(.blue)
                        Text("Создаём пару...").font(.subheadline).foregroundColor(.secondary)
                    }
                    .padding(.vertical, 40)
                } else if let error = viewModel.error {
                    ErrorCard(message: error).padding(.horizontal, 20)
                } else if let pair = viewModel.pair, let code = pair.inviteCode {
                    if viewModel.isActivated {
                        successCard
                    } else {
                        waitingCard
                    }
                    codeCard(code: code)
                }
            }

            Spacer()

            // Кнопка "Перейти в приложение" — всегда доступна
            Button(action: {
                // Сохраняем pairId чтобы код отображался в настройках
                if let pair = viewModel.pair {
                    pairSession.pairId = pair.id
                }
                // Если пара уже активна — полный доступ
                if viewModel.isActivated, let pair = viewModel.pair {
                    pairSession.isConnected = true
                    pairSession.partnerConnected = true
                    pairSession.userId = userId.isEmpty ? nil : userId
                    if let partnerUid = pair.partnerUserId {
                        pairSession.partnerUserId = partnerUid
                    }
                    let myDeviceId = UserDefaults.standard.string(forKey: "deviceId") ?? ""
                    pairSession.partnerDeviceId = (pair.ownerDeviceId == myDeviceId) ? pair.partnerDeviceId : pair.ownerDeviceId
                } else {
                    // Заходим с ограниченным доступом — пара ещё не подключена
                    pairSession.isConnected = true
                    pairSession.partnerConnected = false
                    pairSession.userId = userId.isEmpty ? nil : userId
                }
            }) {
                HStack(spacing: 10) {
                    Image(systemName: viewModel.isActivated ? "arrow.right.circle.fill" : "eye.fill")
                        .font(.system(size: 18))
                    Text("Перейти в приложение")
                        .font(.system(size: 17, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(viewModel.isActivated ? Color.green : Color.blue.opacity(0.8))
                .cornerRadius(14)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
            .disabled(viewModel.isLoading)
        }
    }
    
    var joinPairFlow: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: { withAnimation { showingJoinFlow = false; joinCode = ""; viewModel.error = nil } }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.blue)
                }
                Spacer()
                Text("Присоединиться").font(.system(size: 18, weight: .semibold))
                Spacer()
                Color.clear.frame(width: 20)
            }
            .padding(16)
            
            ScrollView {
                VStack(spacing: 20) {
                    if viewModel.isLoading {
                        VStack(spacing: 16) {
                            ProgressView().tint(.pink)
                            Text("Подключаемся...").font(.subheadline).foregroundColor(.secondary)
                        }
                        .padding(.vertical, 40)
                    } else if let error = viewModel.error {
                        ErrorCard(message: error).padding(.horizontal, 20)
                        
                        // Если ошибка о однополой паре - добавляем кнопку возврата на выбор пола
                        if error.contains("однополые") || error.contains("Однополые") {
                            Button(action: {
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    pairSession.resetGenderAndPair()
                                    viewModel.error = nil
                                    showingJoinFlow = false
                                    joinCode = ""
                                }
                            }) {
                                HStack(spacing: 8) {
                                    Image(systemName: "arrow.uturn.left")
                                    Text("Выбрать другой пол")
                                }
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .foregroundColor(.white)
                                .background(Color.orange)
                                .cornerRadius(10)
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 10)
                        }
                    } else if viewModel.isActivated {
                        successCard
                    }
                    
                    if !viewModel.isActivated && viewModel.error == nil {
                        VStack(spacing: 16) {
                            Text("Введи код от партнёра")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundColor(.secondary)
                            
                            TextField("Например: ABC123", text: Binding(
                                get: { joinCode },
                                set: { joinCode = $0.uppercased() }
                            ))
                                .textContentType(.none)
                                .autocorrectionDisabled()
                                .autocapitalization(.allCharacters)
                                .font(.system(size: 24, weight: .bold, design: .monospaced))
                                .padding(16)
                                .background(Color(.secondarySystemBackground))
                                .cornerRadius(12)
                            
                            HStack(spacing: 12) {
                                Button(action: { withAnimation { showingJoinFlow = false; joinCode = ""; viewModel.error = nil } }) {
                                    Text("Отменить").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 12)
                                        .foregroundColor(.blue).background(Color.blue.opacity(0.1)).cornerRadius(10)
                                }
                                
                                Button(action: { joinPair() }) {
                                    HStack(spacing: 8) {
                                        if viewModel.isLoading { ProgressView().tint(.white) }
                                        else { Image(systemName: "link") }
                                        Text("Подключиться")
                                    }
                                    .fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 12)
                                        .foregroundColor(.white).background(Color.pink).cornerRadius(10)
                                }
                                .disabled(viewModel.isLoading || joinCode.isEmpty)
                            }
                        }
                        .padding(20).background(Color(.systemBackground)).cornerRadius(16).padding(.horizontal, 20)
                    }
                    
                    Spacer(minLength: 20)
                }
                .padding(.vertical, 20)
            }
        }
    }
    
    var successCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 48)).foregroundColor(.green)
            Text("Пара активирована!").font(.system(size: 18, weight: .semibold))
            Text("Вы успешно подключены").font(.caption).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 30).background(Color.green.opacity(0.1))
        .cornerRadius(16).padding(.horizontal, 20)
    }
    
    var waitingCard: some View {
        VStack(spacing: 16) {
            ProgressView().tint(.blue)
            Text("Ожидаем партнёра…").font(.system(size: 16, weight: .semibold))
            Text("Отправь код приглашения партнёру").font(.caption).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 30).background(Color.blue.opacity(0.1))
        .cornerRadius(16).padding(.horizontal, 20)
    }
    
    func codeCard(code: String) -> some View {
        VStack(spacing: 16) {
            Text("Твой код приглашения").font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading).foregroundColor(.secondary)
            
            HStack(spacing: 12) {
                Text(code).font(.system(size: 32, weight: .bold, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .center).padding(16)
                    .background(Color(.secondarySystemBackground)).cornerRadius(12)
                
                Button(action: copyCode) {
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc").font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white).frame(width: 44, height: 44).background(Color.blue).cornerRadius(10)
                }
            }
            

        }
        .padding(20).background(Color(.systemBackground)).cornerRadius(16).padding(.horizontal, 20)
    }
    
    private func initializeDeviceAndUser() async {
        let defaults = UserDefaults.standard
        // Получаем или генерируем deviceId
        if let saved = defaults.string(forKey: "deviceId"), !saved.isEmpty {
            deviceId = saved
        } else {
            let newId = UUID().uuidString
            defaults.set(newId, forKey: "deviceId")
            deviceId = newId
        }
        // Получаем userId из Supabase Auth
        do {
            let authUserId = try await SupabaseClient.shared.client.auth.session.user.id.uuidString
            userId = authUserId
            // Сохраняем в UserDefaults и PairSession сразу
            defaults.set(authUserId, forKey: "pair_user_id")
            pairSession.userId = authUserId
            print("📱 initializeDeviceAndUser: userId=\(userId), deviceId=\(deviceId)")
        } catch {
            print("❌ initializeDeviceAndUser: ошибка получения userId — \(error)")
        }
    }
    
    private func createPair() {
        Task {
            if userId.isEmpty { await initializeDeviceAndUser() }
            await viewModel.loadOrCreatePair(userId: userId, deviceId: deviceId, role: pairSession.selectedGender, session: pairSession)
            if viewModel.pair != nil { viewModel.startPollingActivation(session: pairSession) }
        }
    }
    
    private func joinPair() {
        Task {
            if userId.isEmpty { await initializeDeviceAndUser() }
            await viewModel.joinPairByCode(userId: userId, deviceId: deviceId, inviteCode: joinCode.trimmingCharacters(in: .whitespaces), role: pairSession.selectedGender, session: pairSession)
            
            await MainActor.run {
                if let error = viewModel.error, (error.contains("однополые") || error.contains("Однополые")) {
                    print("🚫 Однополые пары не поддерживаются. Показываем кнопку возврата.")
                } else if viewModel.pair != nil {
                    viewModel.startPollingActivation(session: pairSession)
                }
            }
        }
    }
    
    private func deletePairAndReturn() async {
        print("🗑️ Удаление пары...")
        
        if let pairId = viewModel.pair?.id {
            do {
                try await PairService.shared.deletePair(pairId: pairId)
                print("✅ Пара удалена из БД")
            } catch {
                print("❌ Ошибка при удалении пары: \(error.localizedDescription)")
            }
        }
        
        await MainActor.run {
            viewModel.pair = nil
            viewModel.error = nil
            viewModel.isLoading = false
            viewModel.stopPollingActivation()
            showingCreateFlow = false
        }
    }
    
    private func copyCode() {
        if let code = viewModel.pair?.inviteCode {
            UIPasteboard.general.string = code
            isCopied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { isCopied = false }
        }
    }
}

struct PairActionButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let backgroundColor: Color
    let isAnimated: Bool
    let delay: Double
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.system(size: 28)).foregroundColor(.white)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                    Text(subtitle).font(.system(size: 13, weight: .regular)).foregroundColor(.white.opacity(0.8))
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundColor(.white.opacity(0.6))
            }
            .padding(20).frame(maxWidth: .infinity).background(backgroundColor).cornerRadius(16)
            .shadow(color: backgroundColor.opacity(0.3), radius: 8, x: 0, y: 4)
            .opacity(isAnimated ? 1 : 0).offset(y: isAnimated ? 0 : 20)
        }
        .animation(.easeOut(duration: 0.6).delay(delay), value: isAnimated)
    }
}

struct ErrorCard: View {
    let message: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 20)).foregroundColor(.red)
            Text(message).font(.caption).foregroundColor(.red).lineLimit(3)
            Spacer()
        }
        .padding(16).background(Color.red.opacity(0.1)).cornerRadius(12)
    }
}

#Preview {
    PairSetupScreen().environmentObject(PairSession())
}
