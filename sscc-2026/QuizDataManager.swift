import Foundation
import Combine

class QuizDataManager: ObservableObject {
    @Published var questions: [QuizQuestion] = []
    @Published var loadError: String?
    
    init() {
        loadQuestions()
    }
    
    private func loadQuestions() {
        guard let url = Bundle.main.url(forResource: "questions", withExtension: "json") else {
            loadError = "Failed to locate questions.json in bundle."
            return
        }
        
        guard let data = try? Data(contentsOf: url) else {
            loadError = "Failed to load questions.json from bundle."
            return
        }
        
        do {
            self.questions = try JSONDecoder().decode([QuizQuestion].self, from: data)
        } catch {
            loadError = "Failed to decode questions.json: \(error.localizedDescription)"
        }
    }
}
