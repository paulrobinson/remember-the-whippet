import SwiftUI

/// The ring at the top of Today: the number left in the middle (the same as the app icon
/// badge), filling as today's tasks are completed. Full with a tick when nothing is left.
struct ProgressRing: View {
    let left: Int
    let done: Int

    var body: some View {
        let total = left + done
        let fraction = total == 0 ? 1 : Double(done) / Double(total)
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 8)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if left == 0 {
                Image(systemName: "checkmark").font(.title2.weight(.bold)).foregroundStyle(Theme.accent)
            } else {
                VStack(spacing: 0) {
                    Text("\(left)").font(.system(size: 28, weight: .bold)).monospacedDigit()
                    Text("left").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 76, height: 76)
        .animation(.easeOut, value: fraction)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(left == 0 ? "All done, \(done) completed today" : "\(left) left, \(done) done today")
    }
}

/// Ring, title and "Tue 22 Dec · 3 done" at the top of Today.
struct TodayHeader: View {
    let left: Int
    let done: Int
    let dateText: String

    var body: some View {
        HStack(spacing: 16) {
            ProgressRing(left: left, done: done)
            VStack(alignment: .leading, spacing: 4) {
                Text("Today").font(.largeTitle.weight(.bold))
                Text("\(dateText) \u{00B7} \(done) done")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }
}

/// Shown on Today when nothing is left.
struct AllDoneView: View {
    let done: Int
    let tomorrow: Int

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.title.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 64, height: 64)
                .background(Theme.accent.opacity(0.12), in: Circle())
            Text("All done for today").font(.title3.weight(.bold))
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private var summary: String {
        let completed = done == 1 ? "1 task completed." : "\(done) tasks completed."
        let next = tomorrow == 0 ? "Nothing due tomorrow." : (tomorrow == 1 ? "Tomorrow has 1." : "Tomorrow has \(tomorrow).")
        return done == 0 ? next : "\(completed) \(next)"
    }
}

/// "Postponed to tomorrow      Undo", shown above the tab bar after a swipe.
struct UndoBar: View {
    let message: String
    let undo: () -> Void

    var body: some View {
        HStack {
            Text(message).lineLimit(1).foregroundStyle(.white)
            Spacer(minLength: 12)
            Button("Undo", action: undo)
                .fontWeight(.bold)
                .foregroundStyle(Color(red: 0.5, green: 0.84, blue: 0.82))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color(red: 0.10, green: 0.11, blue: 0.12), in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
    }
}

/// The gear in the top right of Today, Week and Lists.
struct SettingsButton: View {
    @State private var showing = false

    var body: some View {
        Button("Settings", systemImage: "gearshape") { showing = true }
            .sheet(isPresented: $showing) { SettingsView() }
    }
}
