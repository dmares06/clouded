import Foundation

/// The calendar operations `DataStore` needs. The Mac's `CalendarManager` conforms;
/// the iPhone app passes `nil` until it gets its own calendar integration.
protocol CalendarEventWriting: AnyObject {
    func createAllDayEvent(title: String, date: Date) -> String?
    func deleteEvent(identifier: String)
}
