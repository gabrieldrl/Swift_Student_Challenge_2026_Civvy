import Foundation
import EventKit

class CalendarManager {
    static let shared = CalendarManager()
    private let eventStore = EKEventStore()
    
    func requestAccess(completion: @escaping (Bool) -> Void) {
        eventStore.requestFullAccessToEvents { granted, _ in
            Task { @MainActor in
                completion(granted)
            }
        }
    }
    
    func addCalendarEvent(
        title: String,
        date: Date,
        notes: String?,
        completion: @escaping (Bool) -> Void
    ) {
        let status = EKEventStore.authorizationStatus(for: .event)
        
        let createTheEvent = { [weak self] in
            self?.createEvent(title: title, date: date, notes: notes)
            completion(true)
        }
        
        switch status {
        case .fullAccess, .writeOnly:
            createTheEvent()
        case .notDetermined:
            requestAccess { granted in
                if granted {
                    createTheEvent()
                } else {
                    completion(false)
                }
            }
        default:
            completion(false)
        }
    }
    
    private func createEvent(title: String, date: Date, notes: String?) {
        let event = EKEvent(eventStore: eventStore)
        event.title = title
        event.isAllDay = true
        event.startDate = date
        event.endDate = date
        event.notes = notes
        event.calendar = eventStore.defaultCalendarForNewEvents
        
        do {
            try eventStore.save(event, span: .thisEvent)
        } catch {
            print("Failed to save event with error: \(error)")
        }
    }
}
