import Charts
import SwiftUI

/// Decides how aggressively to bucket data + how often to label the X-axis of a
/// time-series chart, so that 7-day / 30-day / 90-day / 1-year ranges all
/// render with roughly the same visual density on an iPhone screen.
///
/// Charts ask `Self.auto(for: range)` once and use the returned `granularity`
/// to bucket their data points and `axisStrideDays(forSpan:)` to set the
/// axis label cadence.
enum ChartResolution: Equatable {
    case daily
    case weekly
    case monthly

    /// Default resolution per TimeRange. Charts that want a different default
    /// (e.g. CalorieChart wants weekly at 90T while MacroDistribution wants
    /// monthly there) can override.
    static func auto(for range: TimeRange) -> ChartResolution {
        switch range {
        case .week:    return .daily
        case .month:   return .weekly
        case .quarter: return .weekly
        case .year:    return .monthly
        case .custom:  return .daily
        }
    }

    /// Coarser bucketing for charts where dense bars compete for very little
    /// width (the macro-distribution stacked-bar is the motivating case — at
    /// 90T 13 weekly bars are unreadable on an iPhone, 3 monthly bars work).
    static func coarse(for range: TimeRange) -> ChartResolution {
        switch range {
        case .week:    return .daily
        case .month:   return .weekly
        case .quarter: return .monthly
        case .year:    return .monthly
        case .custom:  return .daily
        }
    }

    var calendarComponent: Calendar.Component {
        switch self {
        case .daily:   return .day
        case .weekly:  return .weekOfYear
        case .monthly: return .month
        }
    }

    /// Day-stride for `AxisMarks(values: .stride(by: .day, count: …))` that
    /// targets ~6 visible labels regardless of the date span. Use this for
    /// charts whose data points stay at daily resolution (weight points, the
    /// adherence per-week breakdown, etc.) — bucketed charts should set their
    /// stride via `calendarComponent` instead.
    static func axisStrideDays(forSpanDays days: Int) -> Int {
        let target = 6
        return max(1, Int((Double(days) / Double(target)).rounded()))
    }
}

/// Adds the year to date axis labels, but only when the chart spans a New Year:
/// on the first label and on the first label of the new year. It goes on a second
/// line so the labels stay as narrow as before.
struct YearAwareAxis {
    private let spansNewYear: Bool
    private let stride: Calendar.Component
    private let count: Int

    init(from start: Date, to end: Date, stride: Calendar.Component, count: Int) {
        spansNewYear = !DateHelper.isSameYear(start, end)
        self.stride = stride
        self.count = count
    }

    func showsYear(at date: Date, isFirst: Bool) -> Bool {
        guard spansNewYear else { return false }
        if isFirst { return true }
        guard let previous = Calendar.current.date(byAdding: stride, value: -count, to: date) else { return false }
        return !DateHelper.isSameYear(previous, date)
    }

    func label(for date: Date, isFirst: Bool, format: Date.FormatStyle) -> String {
        let text = date.formatted(format)
        guard showsYear(at: date, isFirst: isFirst) else { return text }
        let year = Calendar.current.component(.year, from: date)
        // Monthly columns are too narrow for two full years next to each other.
        return stride == .month ? "\(text)\n’\(String(format: "%02d", year % 100))" : "\(text)\n\(year)"
    }

    /// The matching X-axis for a chart.
    func marks(format: Date.FormatStyle = .dateTime.day().month(.abbreviated), centered: Bool? = true, gridLines: Bool = false) -> some AxisContent {
        AxisMarks(values: .stride(by: stride, count: count)) { value in
            if gridLines { AxisGridLine() }
            AxisValueLabel(centered: centered) {
                if let date = value.as(Date.self) {
                    Text(label(for: date, isFirst: value.index == 0, format: format))
                        .multilineTextAlignment(.center)
                }
            }
        }
    }
}
