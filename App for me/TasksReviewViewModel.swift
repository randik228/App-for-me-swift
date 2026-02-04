//
//  TasksReviewViewModel.swift
//  App for me
//
//  Created by Alex on 04.02.2026.
//


import Foundation
import Combine

@MainActor
final class TasksReviewViewModel: ObservableObject {
    @Published var reviewItems: [TaskDTO] = []
    @Published var isLoading = false
    @Published var error: String?

    func load(deviceId: String?) async {
        isLoading = true
        error = nil
        do {
            let all = try await SupabaseClient.shared.fetchTasks(for: deviceId)
            reviewItems = all.filter { $0.status == .inReview && $0.enabled }
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    func approve(_ task: TaskDTO) async {
        try? await SupabaseClient.shared.updateTaskStatus(taskId: task.id, status: .done)
    }

    func reject(_ task: TaskDTO) async {
        try? await SupabaseClient.shared.updateTaskStatus(taskId: task.id, status: .inProgress)
    }
}
