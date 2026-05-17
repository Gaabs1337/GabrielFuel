import Foundation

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
