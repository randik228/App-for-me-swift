//
//  TasksEditorViewModel.swift
//  App for me
//
//  Created by Alex on 04.02.2026.
//


import Foundation
import Combine

@MainActor
final class TasksEditorViewModel: ObservableObject {
    @Published var items: [TaskDTO] = []
    @Published var isLoading = false
    @Published var error: String?

    func load(deviceId: String?) async {
        isLoading = true
        error = nil

        // Выполняем сеть/декодирование вне главного актора,
        // возвращаемся на главный только для публикации.
        do {
            let fetched = try await Task.detached(priority: .userInitiated) {
                try await SupabaseClient.shared.fetchTasks(for: deviceId)
            }.value

            self.items = fetched
        } catch {
            self.error = error.localizedDescription
        }

        isLoading = false
    }

    func save(_ task: TaskDTO) async {
        do {
            try await SupabaseClient.shared.saveTask(task)
            // перезагрузка списка при необходимости выполняется снаружи
        } catch {
            self.error = error.localizedDescription
        }
    }

    func setStatus(taskId: String, status: TaskStatus) async {
        do {
            try await SupabaseClient.shared.updateTaskStatus(taskId: taskId, status: status)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func delete(taskId: String) async {
        do {
            try await SupabaseClient.shared.deleteTask(id: taskId)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
