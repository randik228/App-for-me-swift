//  TasksReviewScreen.swift
//  App for me
//
//  Показывает задания на проверке (status == .inReview) и отображает награду в сердечках.
//

import SwiftUI

private struct RewardBadge: View {
    let hearts: Int
    var body: some View {
        if hearts > 0 {
            HStack(spacing: 4) {
                Text("+\(hearts)")
                Image(systemName: "heart.fill")
            }
            .font(.caption2)
            .foregroundColor(.red)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.red.opacity(0.12))
            .cornerRadius(6)
            .accessibilityLabel("Награда \(hearts) сердечек")
        }
    }
}

struct TasksReviewScreen: View {
    @StateObject private var viewModel = TasksReviewViewModel()
    let deviceId: String?

    var body: some View {
        VStack {
            if viewModel.isLoading {
                ProgressView("Загружаем задания на проверке...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = viewModel.error {
                VStack(spacing: 8) {
                    Text("Ошибка")
                        .font(.headline)
                    Text(error)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.red)
                    Button("Повторить") {
                        Task { await viewModel.load(deviceId: deviceId) }
                    }
                    .padding(.top, 8)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.reviewItems.isEmpty {
                Text("Пока нет заданий на проверке")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(viewModel.reviewItems) { task in
                        TaskReviewRow(
                            task: task,
                            onApprove: {
                                Task {
                                    await viewModel.approve(task)
                                    await viewModel.load(deviceId: deviceId)
                                }
                            },
                            onReject: {
                                Task {
                                    await viewModel.reject(task)
                                    await viewModel.load(deviceId: deviceId)
                                }
                            }
                        )
                    }
                }
            }
        }
        .navigationTitle("Проверка заданий")
        .task { await viewModel.load(deviceId: deviceId) }
        .onChange(of: deviceId) { _, newId in
            Task { await viewModel.load(deviceId: newId) }
        }
    }
}

private struct TaskReviewRow: View {
    let task: TaskDTO
    let onApprove: () -> Void
    let onReject: () -> Void

    private var titleText: String {
        task.title.isEmpty ? "(без названия)" : task.title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(titleText)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                RewardBadge(hearts: task.rewardHearts) // 👈 бейдж награды
            }

            if let desc = task.description, !desc.isEmpty {
                Text(desc)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            HStack {
                Text("Сложность: \(task.difficulty.title)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
                Text("Статус: \(task.status.title)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    onReject()
                } label: {
                    Label("Отклонить", systemImage: "xmark.circle")
                }
                .buttonStyle(.bordered)

                Button {
                    onApprove()
                } label: {
                    Label("Принять", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 6)
    }
}
