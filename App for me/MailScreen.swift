import SwiftUI

// MARK: - MailScreen (главный экран почты)

struct MailScreen: View {
    @EnvironmentObject var pairSession: PairSession

    @State private var selectedTab = 0
    @State private var inbox: [PairMailDTO] = []
    @State private var sent: [PairMailDTO] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showCompose = false
    @State private var pollingTask: Task<Void, Never>?

    private var pairId: String? { pairSession.pairId }
    private var myUserId: String? { pairSession.userId }
    private var partnerUserId: String? { pairSession.partnerUserId }
    private var isPairActive: Bool { pairSession.isPairComplete }
    @Environment(\.colorScheme) var colorScheme

    private var isGirl: Bool { pairSession.selectedGender == "girl" }
    private var accentColor: Color {
        isGirl ? Color(red: 0.55, green: 0.35, blue: 1.0) : .blue
    }
    private var bgColor: Color {
        if isGirl {
            return colorScheme == .dark
                ? Color(red: 0.12, green: 0.08, blue: 0.18)
                : Color(red: 1.0, green: 0.94, blue: 0.97)
        }
        return Color(.systemGroupedBackground)
    }

    var body: some View {
        NavigationView {
            Group {
                if !isPairActive {
                    waitingView
                } else {
                    mailListView
                }
            }
            .background(bgColor.ignoresSafeArea())
            .navigationTitle("Почта")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isPairActive {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { showCompose = true } label: {
                            Image(systemName: "square.and.pencil")
                                .foregroundColor(accentColor)
                        }
                    }
                }
            }
            .sheet(isPresented: $showCompose) {
                ComposeMailView(
                    receiverUserId: partnerUserId ?? "",
                    senderUserId: myUserId ?? "",
                    pairId: pairId ?? "",
                    accentColor: accentColor,
                    onSent: { Task { await loadMessages() } }
                )
            }
        }
        .tint(accentColor)
        .onAppear {
            Task {
                // Всегда подгружаем актуальные данные пары из БД
                await refreshPairData()
                if isPairActive {
                    await loadMessages()
                    startPolling()
                }
            }
        }
        .onDisappear { stopPolling() }
    }

    // MARK: - Subviews

    private var waitingView: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "envelope.badge")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            Text("Ожидаем подключение партнёра…")
                .font(.headline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await loadMessages() }
            } label: {
                Label("Обновить", systemImage: "arrow.clockwise")
                    .padding(.horizontal, 24).padding(.vertical, 10)
                    .background(accentColor)
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
            Spacer()
        }
        .padding()
    }

    private var mailListView: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                // Ошибка
                if let err = errorMessage {
                    Text("⚠️ \(err)")
                        .font(.caption).foregroundColor(.orange)
                        .padding(.horizontal).padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.08))
                }

                // Сегмент
                Picker("", selection: $selectedTab) {
                    Text("Входящие").tag(0)
                    Text("Исходящие").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                // Список
                if isLoading && inbox.isEmpty && sent.isEmpty {
                    Spacer()
                    ProgressView("Загрузка…")
                    Spacer()
                } else {
                    let items = selectedTab == 0 ? inbox : sent
                    if items.isEmpty {
                        Spacer()
                        VStack(spacing: 12) {
                            Text(selectedTab == 0 ? "💌" : "📤")
                                .font(.system(size: 48))
                            Text(selectedTab == 0 ? "Входящих писем нет" : "Отправленных нет")
                                .foregroundColor(.secondary)
                                .font(.subheadline)
                        }
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(items) { message in
                                    NavigationLink {
                                        MailDetailScreen(
                                            message: message,
                                            isIncoming: selectedTab == 0,
                                            onRead: { markLocallyRead(id: message.id) }
                                        )
                                    } label: {
                                        MailRowView(message: message, isIncoming: selectedTab == 0)
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 5)
                                    }
                                    .buttonStyle(.plain)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            deleteMessage(message: message, fromInbox: selectedTab == 0)
                                        } label: {
                                            Label("Удалить", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                            .padding(.bottom, 90) // отступ под кнопку
                        }
                        .refreshable { await loadMessages() }
                    }
                }
            }

            // Кнопка "+ Новое письмо" снизу
            Button {
                showCompose = true
            } label: {
                Text("+ Новое письмо")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(accentColor)
                    .cornerRadius(16)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .onChange(of: selectedTab) { Task { await loadMessages() } }
    }

    // MARK: - Data

    /// Подгружаем пару из базы по pairId и заполняем userId / partnerUserId
    private func refreshPairData() async {
        guard let pairId else { return }
        print("🔄 MailScreen.refreshPairData: pairId=\(pairId)")
        do {
            guard let pair = try await PairService.shared.fetchPairById(pairId: pairId) else {
                print("⚠️ MailScreen.refreshPairData: пара не найдена")
                return
            }

            let deviceId = UserDefaults.standard.string(forKey: "deviceId") ?? ""
            print("🔄 refreshPairData: deviceId=\(deviceId)")
            print("🔄 refreshPairData: pair.ownerDeviceId=\(pair.ownerDeviceId ?? "nil")")
            print("🔄 refreshPairData: pair.partnerDeviceId=\(pair.partnerDeviceId ?? "nil")")
            print("🔄 refreshPairData: pair.ownerUserId=\(pair.ownerUserId ?? "nil")")
            print("🔄 refreshPairData: pair.partnerUserId=\(pair.partnerUserId ?? "nil")")
            print("🔄 refreshPairData: pair.activatedAt=\(pair.activatedAt?.description ?? "nil")")

            let iAmOwner = pair.ownerDeviceId == deviceId

            // Определяем userId текущего пользователя
            let myId = iAmOwner ? pair.ownerUserId : pair.partnerUserId

            // Определяем partnerId — ТОЛЬКО если пара активирована
            let partnerId: String?
            if pair.activatedAt != nil {
                // Пара активирована — партнёр точно есть
                partnerId = iAmOwner ? pair.partnerUserId : pair.ownerUserId
            } else {
                // Пара НЕ активирована — партнёра нет, не присваиваем!
                partnerId = nil
            }

            print("🔄 refreshPairData: iAmOwner=\(iAmOwner) → myId=\(myId ?? "nil"), partnerId=\(partnerId ?? "nil")")

            await MainActor.run {
                if let myId { pairSession.userId = myId }
                if let partnerId { pairSession.partnerUserId = partnerId }

                if pair.activatedAt != nil {
                    pairSession.isConnected = true
                    pairSession.partnerConnected = true
                }
            }

            print("✅ refreshPairData: userId=\(pairSession.userId ?? "nil"), partnerUserId=\(pairSession.partnerUserId ?? "nil")")
        } catch {
            print("⚠️ MailScreen.refreshPairData error: \(error)")
        }
    }

    private func loadMessages() async {
        guard let pairId, let myUserId else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            async let i = SupabaseClient.shared.fetchInbox(pairId: pairId, myUserId: myUserId)
            async let s = SupabaseClient.shared.fetchSent(pairId: pairId, myUserId: myUserId)
            (inbox, sent) = try await (i, s)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteMessage(message: PairMailDTO, fromInbox: Bool) {
        guard let myUserId else { return }
        let isSender = message.senderUserId == myUserId
        Task {
            do {
                try await SupabaseClient.shared.deleteMailForMe(
                    messageId: message.id, myUserId: myUserId, isSender: isSender)
                await loadMessages()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func markLocallyRead(id: String) {
        if let idx = inbox.firstIndex(where: { $0.id == id }) {
            inbox[idx].readAt = Date()
        }
    }

    private func startPolling() {
        stopPolling()
        pollingTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                guard !Task.isCancelled else { break }
                await loadMessages()
            }
        }
    }

    private func stopPolling() { pollingTask?.cancel(); pollingTask = nil }
}

// MARK: - MailRowView

struct MailRowView: View {
    let message: PairMailDTO
    let isIncoming: Bool
    @EnvironmentObject var pairSession: PairSession
    @Environment(\.colorScheme) var colorScheme

    private var isUnread: Bool { isIncoming && message.readAt == nil }
    private var isGirl: Bool { pairSession.selectedGender == "girl" }
    private var accentColor: Color {
        isGirl ? Color(red: 0.55, green: 0.35, blue: 1.0) : .blue
    }
    private var cardColor: Color {
        if isGirl {
            return colorScheme == .dark
                ? Color(red: 0.18, green: 0.12, blue: 0.26)
                : Color(red: 1.0, green: 0.97, blue: 0.99)
        }
        return Color(.secondarySystemGroupedBackground)
    }

    var body: some View {
        HStack(spacing: 14) {
            // Иконка
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.15))
                    .frame(width: 46, height: 46)
                Text(isIncoming ? "💌" : "📤")
                    .font(.system(size: 22))
            }

            // Контент
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(message.subject?.isEmpty == false ? message.subject! : "Без темы")
                        .font(.system(size: 15, weight: isUnread ? .bold : .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text(timeString(message.createdAt))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                Text(message.body)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            // Стрелка + индикатор
            VStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(accentColor.opacity(0.7))
                if isUnread {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 8, height: 8)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(cardColor)
        .cornerRadius(16)
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.3 : 0.06), radius: 8, x: 0, y: 3)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isUnread ? accentColor.opacity(0.4) : Color.clear, lineWidth: 1.5)
        )
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }

    private func timeString(_ date: Date?) -> String {
        guard let date else { return "" }
        let df = DateFormatter()
        df.locale = Locale.current
        df.timeZone = TimeZone.current
        if Calendar.current.isDateInToday(date) { df.dateFormat = "HH:mm" }
        else if Calendar.current.isDateInYesterday(date) { return "Вчера" }
        else { df.dateFormat = "dd.MM.yy" }
        return df.string(from: date)
    }
}

// MARK: - MailDetailScreen

struct MailDetailScreen: View {
    let message: PairMailDTO
    let isIncoming: Bool
    let onRead: () -> Void

    @EnvironmentObject var pairSession: PairSession
    @Environment(\.colorScheme) var colorScheme

    private var isGirl: Bool { pairSession.selectedGender == "girl" }
    private var accentColor: Color { isGirl ? Color(red: 0.55, green: 0.35, blue: 1.0) : .blue }
    private var bgColor: Color {
        isGirl
            ? (colorScheme == .dark ? Color(red: 0.12, green: 0.08, blue: 0.18) : Color(red: 1.0, green: 0.94, blue: 0.97))
            : Color(.systemGroupedBackground)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(message.subject?.isEmpty == false ? message.subject! : "Без темы")
                    .font(.title2).fontWeight(.semibold)
                if let date = message.createdAt {
                    Text(fullDate(date))
                        .font(.caption).foregroundColor(.secondary)
                }
                Divider()
                Text(message.body).font(.body)
                Spacer()
            }
            .padding()
        }
        .background(bgColor.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .tint(accentColor)
        .onAppear {
            if isIncoming && message.readAt == nil {
                onRead()
                Task { try? await SupabaseClient.shared.markRead(messageId: message.id) }
            }
        }
    }

    private func fullDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale.current; df.timeZone = TimeZone.current
        df.dateFormat = "dd.MM.yyyy, HH:mm"
        return df.string(from: date)
    }
}

// MARK: - ComposeMailView

struct ComposeMailView: View {
    let receiverUserId: String
    let senderUserId: String
    let pairId: String
    let accentColor: Color
    let onSent: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) var colorScheme
    @EnvironmentObject var pairSession: PairSession
    @State private var subject = ""
    @State private var messageText = ""
    @State private var isSending = false
    @State private var sendError: String?

    private var isGirl: Bool { pairSession.selectedGender == "girl" }
    private var bgColor: Color {
        isGirl
            ? (colorScheme == .dark ? Color(red: 0.12, green: 0.08, blue: 0.18) : Color(red: 1.0, green: 0.94, blue: 0.97))
            : Color(.systemGroupedBackground)
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Тема")) {
                    TextField("Тема (опционально)", text: $subject)
                }
                Section(header: Text("Сообщение")) {
                    TextEditor(text: $messageText)
                        .frame(minHeight: 150)
                }
                if let err = sendError {
                    Section {
                        Text("⚠️ \(err)").foregroundColor(.red).font(.caption)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(bgColor.ignoresSafeArea())
            .navigationTitle("Новое письмо")
            .navigationBarTitleDisplayMode(.inline)
            .tint(accentColor)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Отменить") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button("Отправить") { Task { await send() } }
                            .disabled(
                                messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            )
                    }
                }
            }
        }
    }

    private func send() async {
        // Детальный лог для дебага
        print("📮 ComposeMailView.send: СТАРТ")
        print("   pairId      = '\(pairId)'")
        print("   senderUserId   = '\(senderUserId)'")
        print("   receiverUserId = '\(receiverUserId)'")

        // Проверка что пара активирована (оба ID заполнены и разные)
        guard !pairId.isEmpty else {
            sendError = "ID пары не найден. Попробуйте позже."
            print("❌ send: pairId пустой")
            return
        }
        guard !senderUserId.isEmpty else {
            sendError = "Ваш ID не определён. Попробуйте перезайти."
            print("❌ send: senderUserId пустой")
            return
        }
        guard !receiverUserId.isEmpty else {
            sendError = "Пара ещё не подключена — нет партнёра."
            print("❌ send: receiverUserId пустой")
            return
        }
        guard senderUserId != receiverUserId else {
            sendError = "Ошибка: ID отправителя и получателя совпадают. Пара не синхронизирована."
            print("❌ send: senderUserId == receiverUserId (\(senderUserId)) — это баг!")
            return
        }
        guard !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            sendError = "Введите текст письма."
            return
        }

        isSending = true; sendError = nil
        print("📮 send: всё OK, отправляем...")
        do {
            try await SupabaseClient.shared.sendMail(
                pairId: pairId,
                senderUserId: senderUserId,
                receiverUserId: receiverUserId,
                subject: subject.isEmpty ? nil : subject,
                body: messageText
            )
            print("✅ send: письмо отправлено успешно")
            onSent()
            dismiss()
        } catch {
            sendError = error.localizedDescription
            print("❌ ComposeMailView.send error: \(error)")
        }
        isSending = false
    }
}

#Preview {
    MailScreen()
        .environmentObject(PairSession())
}
