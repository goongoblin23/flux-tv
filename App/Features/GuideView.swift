import IPTVCore
import SwiftUI

struct GuideView: View {
    var channels: [LiveChannel]
    var guide: EPGIndex
    var onPlay: (LiveChannel) -> Void

    @State private var anchor = GuideView.hourFloor(Date())

    private let minuteWidth: CGFloat = 4.2
    private let rowHeight: CGFloat = 68
    private let nameWidth: CGFloat = 128
    private var windowStart: Date { anchor.addingTimeInterval(-30 * 60) }
    private var windowEnd: Date { windowStart.addingTimeInterval(3 * 60 * 60) }
    private var windowWidth: CGFloat { CGFloat(windowEnd.timeIntervalSince(windowStart) / 60) * minuteWidth }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { shift(-2) } label: { Image(systemName: "chevron.left") }
                Spacer()
                Button("Now") { anchor = Self.hourFloor(Date()) }
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button { shift(2) } label: { Image(systemName: "chevron.right") }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Text(windowLabel)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)

            if channels.isEmpty {
                ContentUnavailableView("No channels", systemImage: "calendar", description: Text("Choose a category with channels to see the guide."))
            } else {
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        VStack(spacing: 0) {
                            Color.clear.frame(width: nameWidth, height: 28)
                            ForEach(channels) { channel in
                                Button { onPlay(channel) } label: {
                                    HStack(spacing: 8) {
                                        Artwork(url: channel.logoURL, systemName: "tv", cornerRadius: 6)
                                            .frame(width: 28, height: 28)
                                        Text(channel.name)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(width: nameWidth, height: rowHeight, alignment: .leading)
                                    .padding(.leading, 12)
                                }
                                .buttonStyle(.plain)
                                .background(Theme.background)
                            }
                        }
                        ScrollView(.horizontal, showsIndicators: true) {
                            VStack(spacing: 0) {
                                timeline
                                    .frame(width: windowWidth, height: 28, alignment: .leading)
                                ForEach(channels) { channel in
                                    programRow(channel)
                                        .frame(width: windowWidth, height: rowHeight, alignment: .leading)
                                }
                            }
                            .frame(width: windowWidth, alignment: .leading)
                            .overlay(alignment: .topLeading) { nowMarker }
                        }
                    }
                }
            }
            if channels.count == 80 {
                Text("Showing the first 80 channels in this list.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.vertical, 8)
            }
        }
        .lumenScreen()
        .navigationTitle("Guide")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var timeline: some View {
        let hours = stride(from: 0, to: 4, by: 1).map { windowStart.addingTimeInterval(Double($0) * 3600) }
        return ZStack(alignment: .topLeading) {
            ForEach(Array(hours.enumerated()), id: \.offset) { _, date in
                Text(date.formatted(date: .omitted, time: .shortened))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .offset(x: xPosition(date))
            }
        }
    }

    private func programRow(_ channel: LiveChannel) -> some View {
        let programmes = guide.programmes(epgID: channel.epgChannelID, displayName: channel.name, from: windowStart, to: windowEnd)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.surface)
                .frame(width: windowWidth - 8, height: rowHeight - 8)
                .offset(y: 4)
            if programmes.isEmpty {
                Text("No guide data")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.leading, 10)
                    .frame(height: rowHeight, alignment: .leading)
            }
            ForEach(programmes) { programme in
                let start = max(programme.start, windowStart)
                let end = min(programme.end, windowEnd)
                let width = max(xPosition(end) - xPosition(start) - 4, 8)
                Button { onPlay(channel) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(programme.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        if let subtitle = programme.subtitle ?? programme.category {
                            Text(subtitle)
                                .font(.caption2)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(width: width, height: rowHeight - 10, alignment: .leading)
                    .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .offset(x: xPosition(start), y: 5)
            }
        }
    }

    private var nowMarker: some View {
        let now = Date()
        let height = 28 + CGFloat(channels.count) * rowHeight
        return Group {
            if now >= windowStart && now <= windowEnd {
                Rectangle()
                    .fill(Theme.live)
                    .frame(width: 2, height: height)
                    .offset(x: xPosition(now))
            }
        }
    }

    private var windowLabel: String {
        let start = windowStart.formatted(date: .omitted, time: .shortened)
        let end = windowEnd.formatted(date: .abbreviated, time: .shortened)
        return "\(start) – \(end)"
    }

    private func xPosition(_ date: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(windowStart) / 60) * minuteWidth
    }

    private func shift(_ hours: Int) {
        anchor = anchor.addingTimeInterval(Double(hours) * 3600)
    }

    private static func hourFloor(_ date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        return calendar.date(from: parts) ?? date
    }
}
