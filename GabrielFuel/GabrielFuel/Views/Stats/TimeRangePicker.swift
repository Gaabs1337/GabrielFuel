import SwiftUI

struct TimeRangePickerView: View {
    @Bindable var viewModel: StatsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Zeitraum", selection: $viewModel.timeRange) {
                ForEach(TimeRange.allCases, id: \.self) { range in
                    Text(range.rawValue).tag(range)
                }
            }
            .pickerStyle(.segmented)

            if viewModel.timeRange == .custom {
                HStack {
                    DatePicker("Von", selection: $viewModel.customStart, displayedComponents: .date)
                    DatePicker("Bis", selection: $viewModel.customEnd, displayedComponents: .date)
                }
                .labelsHidden()
                .font(.caption)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
