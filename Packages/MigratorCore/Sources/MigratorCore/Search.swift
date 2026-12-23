import Foundation

/// Words typed into a search field, matched against a list of searchable words.
///
/// Every typed word must be the start of some searchable word, ignoring case
/// and accents, so "jul 2019" finds "July 4, 2019" and "vid" finds "Video".
public struct SearchQuery: Sendable, Hashable {
    public let terms: [String]

    public init(_ text: String) {
        terms = SearchQuery.words(in: text)
    }

    public var isEmpty: Bool { terms.isEmpty }

    /// True when every term starts one of `words`. An empty query matches everything.
    public func matches(words: [String]) -> Bool {
        guard !terms.isEmpty else { return true }
        let haystack = words.flatMap(SearchQuery.words(in:))
        return terms.allSatisfy { term in haystack.contains { $0.hasPrefix(term) } }
    }

    /// True when every term starts a word of `text`.
    public func matches(_ text: String) -> Bool {
        matches(words: [text])
    }

    /// Lowercased, accent-free words, split on anything that isn't a letter or digit.
    static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }
}

/// Searchable words for a row of the review list.
public enum PlanSearchIndex {
    /// Words for an item: what it is, what will happen to it, and when it was taken
    /// (year, month names, day, and the formatted date in the person's language).
    public static func words(
        for item: PlanItem,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> [String] {
        let context = Context(calendar: calendar, locale: locale)
        return words(for: item, context: context)
    }

    /// Calendar and date formatter, made once per search rather than once per row.
    struct Context {
        let calendar: Calendar
        let formatter: DateFormatter

        init(calendar: Calendar, locale: Locale) {
            var calendar = calendar
            calendar.locale = locale
            self.calendar = calendar
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.locale = locale
            formatter.timeZone = calendar.timeZone
            formatter.dateStyle = .long
            formatter.timeStyle = .none
            self.formatter = formatter
        }
    }

    static func words(for item: PlanItem, context: Context) -> [String] {
        var words: [String] = []

        switch item.source.kind {
        case .photo: words += ["photo", "still"]
        case .livePhoto: words += ["live", "photo"]
        case .video: words += ["video", "movie"]
        case .other: words += ["other"]
        }

        switch item.action {
        case .useOriginal(_, _, let review, let larger):
            words += ["original", "library"]
            if larger { words += ["full", "resolution"] } else { words += ["same", "size"] }
            if review { words += ["check", "review", "match"] }
        case .copySharedVersion:
            words += ["shared", "copy"]
        case .skipDuplicate:
            words += ["skipped", "already", "there", "duplicate"]
        case .unsupported(let reason):
            words += ["can't", "cannot", "unsupported", reason]
        }

        if !item.isIncluded { words += ["left", "out", "excluded"] }

        if let date = item.source.creationDate {
            let calendar = context.calendar
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            if let year = parts.year { words.append(String(year)) }
            if let day = parts.day { words.append(String(day)) }
            if let month = parts.month, (1...12).contains(month) {
                let index = month - 1
                words.append(calendar.monthSymbols[index])
                words.append(calendar.shortMonthSymbols[index])
            }
            words.append(context.formatter.string(from: date))
        }
        return words
    }

    /// Items that match the query, in their original order.
    public static func filter(
        _ items: [PlanItem],
        query: SearchQuery,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> [PlanItem] {
        guard !query.isEmpty else { return items }
        let context = Context(calendar: calendar, locale: locale)
        return items.filter { query.matches(words: words(for: $0, context: context)) }
    }
}
