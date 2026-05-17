import SwiftUI

struct TimeRangePickerView: View {
    @Bindable var viewModel: StatsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Zeitraum", selection: $viewModel.timeRange) {
                // Drops `.custom` so users only see the four pre-baked ranges.
                // The custom case still exists in the enum for backwards-compat
                // with any settings that might still reference it.
                ForEach(TimeRange.pickerCases, id: \.self) { range in
                    Text(range.rawValue).tag(range)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding()
        .premiumCard()
    }
}
