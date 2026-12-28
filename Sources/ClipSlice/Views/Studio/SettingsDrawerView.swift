import SwiftUI

/// Settings tab content for configuring slice strategy, export engine, and inspecting the slice plan.
struct SettingsDrawerView: View {
    @ObservedObject var store: ClipSliceStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeaderLabel("SLICE BY")

                TactileSegmentedControl(
                    options: SplitStrategy.allCases,
                    selection: $store.splitStrategy,
                    label: { $0.rawValue },
                    disabled: store.isSplitting
                )

                SplitStrategyInputsView(
                    strategy: store.splitStrategy,
                    partCount: $store.partCount,
                    chunkDurationSeconds: $store.chunkDurationSeconds,
                    targetSizeValue: $store.targetSizeValue,
                    targetSizeUnit: $store.targetSizeUnit,
                    disabled: store.isSplitting
                )
            }

            Divider().overlay(TactilePalette.subtleBorder)

            ExportEnginePicker(
                selection: $store.exportMode,
                disabled: store.isSplitting
            )

            if !store.plannedSegments.isEmpty || store.isStreamingSlices {
                Divider().overlay(TactilePalette.subtleBorder)

                SlicePlanListView(
                    segments: store.plannedSegments,
                    activeSegmentIndex: store.activeSegmentIndex,
                    completedIndices: Set(store.completedChunks.map(\.index)),
                    isStreaming: store.isStreamingSlices,
                    onSelect: { store.jumpToSegment($0) }
                )
            }
        }
        .padding(12)
    }
}

/// Strategy-specific preset chips and numeric inputs (equal parts, duration, or target size).
struct SplitStrategyInputsView: View {
    let strategy: SplitStrategy
    @Binding var partCount: Int
    @Binding var chunkDurationSeconds: Double
    @Binding var targetSizeValue: Double
    @Binding var targetSizeUnit: SizeUnit
    var disabled: Bool = false

    private let partPresets = [2, 3, 4, 6, 8]
    private let durationPresets: [(label: String, seconds: Double)] = [
        ("15s", 15), ("30s", 30), ("60s", 60), ("3m", 180), ("5m", 300)
    ]
    private let sizePresets: [(label: String, value: Double, unit: SizeUnit)] = [
        ("25 MB", 25, .mb),
        ("50 MB", 50, .mb),
        ("100 MB", 100, .mb),
        ("500 MB", 500, .mb),
        ("1 GB", 1, .gb)
    ]

    var body: some View {
        switch strategy {
        case .equalParts:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(partPresets, id: \.self) { count in
                        TactilePresetChip(
                            title: "\(count)",
                            isSelected: partCount == count,
                            disabled: disabled
                        ) {
                            partCount = count
                        }
                    }
                }

                LabeledContent("Custom parts") {
                    HStack(spacing: 6) {
                        Text("\(partCount)")
                            .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                        Stepper("", value: $partCount, in: 2...50)
                            .labelsHidden()
                            .controlSize(.small)
                            .disabled(disabled)
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
            }

        case .byDuration:
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(durationPresets, id: \.seconds) { preset in
                        TactilePresetChip(
                            title: preset.label,
                            isSelected: abs(chunkDurationSeconds - preset.seconds) < 0.1,
                            disabled: disabled
                        ) {
                            chunkDurationSeconds = preset.seconds
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("30", value: $chunkDurationSeconds, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .disabled(disabled)

                    Text("sec")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)

                    Stepper("", value: $chunkDurationSeconds, in: 1...36000, step: 5)
                        .labelsHidden()
                        .controlSize(.small)
                        .disabled(disabled)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
            }

        case .byTargetSize:
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(sizePresets, id: \.label) { preset in
                        let active = targetSizeUnit == preset.unit && abs(targetSizeValue - preset.value) < 0.01
                        TactilePresetChip(
                            title: preset.label,
                            isSelected: active,
                            disabled: disabled
                        ) {
                            targetSizeValue = preset.value
                            targetSizeUnit = preset.unit
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("1", value: $targetSizeValue, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .disabled(disabled)

                    TactileSegmentedControl(
                        options: SizeUnit.allCases,
                        selection: $targetSizeUnit,
                        label: { $0.rawValue },
                        disabled: disabled
                    )
                    .frame(width: 84)
                }
                .padding(.leading, 12)
                .padding(.trailing, 4)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
            }
        }
    }
}

/// Selector cards for switching between Fast Copy and Accurate Re-encode modes.
struct ExportEnginePicker: View {
    @Binding var selection: ExportSpeedMode
    var disabled: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderLabel("EXPORT ENGINE")

            VStack(spacing: 6) {
                ForEach(ExportSpeedMode.allCases) { mode in
                    let isSelected = selection == mode
                    Button {
                        guard !disabled else { return }
                        withAnimation(.snappy(duration: 0.18)) {
                            selection = mode
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: mode == .fastCopy ? "bolt.fill" : "slider.horizontal.3")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.white : Color.secondary)
                                .frame(width: 26, height: 26)
                                .background(
                                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
                                )

                            VStack(alignment: .leading, spacing: 1) {
                                Text(mode.rawValue)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text(mode == .fastCopy ? "Lossless (-c copy) · Instant" : "libx264 · Millisecond cuts")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14))
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.45))
                        }
                        .padding(9)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.035))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled)
                }
            }
        }
    }
}

/// Interactive list of planned output slices with active and completed status badges.
struct SlicePlanListView: View {
    let segments: [PlannedSegment]
    let activeSegmentIndex: Int
    let completedIndices: Set<Int>
    let isStreaming: Bool
    let onSelect: (PlannedSegment) -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionHeaderLabel("SLICE PLAN (\(segments.count))")
                Spacer()
                if isStreaming {
                    ProgressView()
                        .controlSize(.mini)
                }
            }

            ForEach(segments) { seg in
                let isCurrent = activeSegmentIndex == seg.index
                let isCompleted = completedIndices.contains(seg.index)

                HStack(spacing: 8) {
                    Text(String(format: "%02d", seg.index))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(isCompleted || isCurrent ? Color.white : Color.secondary)
                        .frame(width: 20, height: 20)
                        .background(
                            Circle().fill(
                                isCompleted
                                    ? TactilePalette.success
                                    : (isCurrent ? Color.accentColor : Color.primary.opacity(0.07))
                            )
                        )

                    VStack(alignment: .leading, spacing: 0) {
                        Text("Part \(seg.index)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text("\(Formatters.duration(seg.startTime)) – \(Formatters.duration(seg.startTime + seg.duration))")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text("≈ \(seg.estimatedSizeLabel)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isCurrent ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.035))
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    onSelect(seg)
                }
            }
        }
    }
}
