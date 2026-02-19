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

    var body: some View {
        NavigationView {
            Group {
                if !isPairActive {
                    waitingView
                } else {
                    mailListView
                }
            }
            .navigationTitle("Почта")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isPairActive {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { showCompose = true } label: {
                            Image(systemName: "square.and.pencil")
                        }
                    }
                }
            }
            .sheet(isPresented: $showCompose) {
                ComposeMailView(
                    receiverUserId: partnerUserId ?? "",
                    senderUserId: myUserId ?? "",
                    pairId: pairId ?? "",
                    onSent: { Task { await loadMessages() } }
                )
            }
        }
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
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
            Spacer()
        }
        .padding()
    }

    private var mailListView: some View {
        VStack(spacing: 0) {
            if let err = errorMessage {
                Text("⚠️ \(err)")
                    .font(.caption).foregroundColor(.orange)
                    .padding(.horizontal).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08))
            }

            Picker("", selection: $selectedTab) {
                Text("Входящие").tag(0)
                Text("Исходящие").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal).padding(.vertical, 8)

            if isLoading && inbox.isEmpty && sent.isEmpty {
                Spacer(); ProgressView("Загрузка…"); Spacer()
            } else {
                let items = selectedTab == 0 ? inbox : sent
                if items.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: selectedTab == 0 ? "tray" : "paperplane")
                            .font(.system(size: 40)).foregroundColor(.secondary)
                        Text(selectedTab == 0 ? "Входящих писем нет" : "Отправленных нет")
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(items) { message in
                            NavigationLink {
                                MailDetailScreen(
                                    message: message,
                                    isIncoming: selectedTab == 0,
                                    onRead: { markLocallyRead(id: message.id) }
                                )
                            } label: {
                                MailRowView(message: message, isIncoming: selectedTab == 0)
                            }
                        }
                        .onDelete { offsets in
                            deleteMessages(offsets: offsets, fromInbox: selectedTab == 0)
                        }
                    }
                    .listStyle(.plain)
                }
            }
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

    private func deleteMessages(offsets: IndexSet, fromInbox: Bool) {
        guard let myUserId else { return }
        let items = fromInbox ? inbox : sent
        for index in offsets {
            let msg = items[index]
            let isSender = msg.senderUserId == myUserId
            Task {
                do {
                    try await SupabaseClient.shared.deleteMailForMe(
                        messageId: msg.id, myUserId: myUserId, isSender: isSender)
                    await loadMessages()
                } catch {
                    errorMessage = error.localizedDescription
                }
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

    private var isUnread: Bool { isIncoming && message.readAt == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(message.subject?.isEmpty == false ? message.subject! : "Без темы")
                    .font(isUnread ? .headline : .subheadline)
                    .fontWeight(isUnread ? .bold : .regular)
                    .lineLimit(1)
                Spacer()
                Text(timeString(message.createdAt))
                    .font(.caption).foregroundColor(.secondary)
            }
            Text(message.body)
                .font(.caption).foregroundColor(.secondary).lineLimit(2)
        }
        .padding(.vertical, 4)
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
        .navigationBarTitleDisplayMode(.inline)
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
    let onSent: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var subject = ""
    @State private var messageText = ""
    @State private var isSending = false
    @State private var sendError: String?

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
            .navigationTitle("Новое письмо")
            .navigationBarTitleDisplayMode(.inline)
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
