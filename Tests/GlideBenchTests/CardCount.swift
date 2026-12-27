@testable import GlideBench

/// One line for each question that a scripted, right run of a task puts to the user, so that two builds can be compared: grep "CARD ".
func countCards(_ set: String, _ id: String, _ r: Run) { for q in r.questions ?? [] { print("CARD \(set) \(id): \(q.replacingOccurrences(of: "\n", with: " / "))") } }
