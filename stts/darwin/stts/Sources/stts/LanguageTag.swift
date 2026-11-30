import Foundation

// Accepts "en_us", "en-us"... as "en-US".
func isSameLanguageTag(_ a: String, _ b: String) -> Bool {
  let a = a.replacingOccurrences(of: "_", with: "-")
  let b = b.replacingOccurrences(of: "_", with: "-")
  return a.caseInsensitiveCompare(b) == .orderedSame
}

// "en-US", "en_us" or "en" as "en".
func languageCode(_ tag: String) -> String {
  let code = tag.replacingOccurrences(of: "_", with: "-").split(separator: "-").first ?? ""
  return code.lowercased()
}
