import SwiftUI

struct GirlSettingsScreen: View {

    @EnvironmentObject var pairSession: PairSession

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "heart.circle.fill")
                            .font(.system(size: 44))
                            .foregroundColor(.pink)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Девушка")
                                .font(.headline)
                            Text(UserDefaults.standard.string(forKey: "deviceId") ?? "—")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section(header: Text("Пара")) {
                    HStack {
                        Label("ID пары", systemImage: "link")
                        Spacer()
                        Text(pairSession.pairId ?? "Нет")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    HStack {
                        Label("Статус", systemImage: "checkmark.circle")
                        Spacer()
                        Text(pairSession.isPairComplete ? "Подключена ✅" : "Ожидание...")
                            .font(.caption)
                            .foregroundColor(pairSession.isPairComplete ? .green : .orange)
                    }
                }

                Section(header: Text("Опасная зона")) {
                    Button(role: .destructive) {
                        // отключено
                    } label: {
                        Label("Выйти из пары", systemImage: "xmark.circle")
                            .foregroundColor(.secondary)
                    }
                    .disabled(true)
                }
            }
            .navigationTitle("Настройки")
        }
    }
}
