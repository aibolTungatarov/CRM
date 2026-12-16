import SwiftUI

enum Theme {
    static let accent = Color(red: 0.36, green: 0.33, blue: 0.96)
    static let purple = Color(red: 0.66, green: 0.33, blue: 0.97)
    static let pink = Color(red: 0.93, green: 0.36, blue: 0.62)

    static let aiGradient = LinearGradient(
        colors: [accent, purple, pink],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let aiAngular = AngularGradient(
        colors: [accent, purple, pink, Color.orange, accent],
        center: .center
    )

    static let card = Color(.secondarySystemGroupedBackground)
    static let background = Color(.systemGroupedBackground)
}

enum Formatters {
    private static let grouping: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = " "
        f.maximumFractionDigits = 0
        return f
    }()

    static func money(_ value: Double, compact: Bool = false) -> String {
        if compact {
            let abs = Swift.abs(value)
            if abs >= 1_000_000_000 { return trim(value / 1_000_000_000) + " млрд ₸" }
            if abs >= 1_000_000 { return trim(value / 1_000_000) + " млн ₸" }
            if abs >= 1_000 { return trim(value / 1_000) + " тыс ₸" }
        }
        return (grouping.string(from: NSNumber(value: value)) ?? "\(Int(value))") + " ₸"
    }

    private static func trim(_ v: Double) -> String {
        let s = String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
        return s.hasSuffix(",0") ? String(s.dropLast(2)) : s
    }

    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "ru_RU")))
    }

    static func relativeDay(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "сегодня" }
        if cal.isDateInTomorrow(date) { return "завтра" }
        if cal.isDateInYesterday(date) { return "вчера" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: cal.startOfDay(for: date)).day ?? 0
        if days < 0 { return "\(-days) \(plural(-days, "день", "дня", "дней")) назад" }
        if days < 7 { return "через \(days) \(plural(days, "день", "дня", "дней"))" }
        return shortDate(date)
    }

    static func ago(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named).locale(Locale(identifier: "ru_RU")))
    }

    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let n10 = n % 10, n100 = n % 100
        if n10 == 1 && n100 != 11 { return one }
        if (2...4).contains(n10) && !(12...14).contains(n100) { return few }
        return many
    }
}

// MARK: - Компоненты

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardBackground(padding: padding)) }

    /// Переливающаяся ИИ-рамка.
    func aiGlow(cornerRadius: CGFloat = 20, active: Bool = true) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.aiGradient, lineWidth: active ? 1.5 : 0)
        )
    }
}

struct AIBadge: View {
    var text: String = "AI"
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "sparkles")
            Text(text)
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Theme.aiGradient, in: Capsule())
    }
}

struct AvatarView: View {
    let name: String
    var size: CGFloat = 40

    private var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    private var colors: [Color] {
        let palettes: [[Color]] = [
            [Color(red: 0.40, green: 0.62, blue: 1.0), Theme.accent],
            [Theme.purple, Theme.pink],
            [Color.orange, Theme.pink],
            [Color.teal, Color.blue],
            [Color.green, Color.teal],
            [Color.indigo, Theme.purple],
        ]
        let hash = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palettes[hash % palettes.count]
    }

    var body: some View {
        Text(initials.isEmpty ? "?" : initials)
            .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
    }
}

struct ScoreRing: View {
    let score: Int?
    var size: CGFloat = 56
    var lineWidth: CGFloat = 6

    private var color: Color {
        guard let score else { return .gray }
        switch score {
        case ..<35: return Color(red: 0.94, green: 0.33, blue: 0.38)
        case ..<65: return .orange
        default: return Color(red: 0.20, green: 0.78, blue: 0.47)
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(score ?? 0) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(duration: 0.9), value: score)
            VStack(spacing: -2) {
                Text(score.map { "\($0)" } ?? "—")
                    .font(.system(size: size * 0.32, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                if size >= 50 {
                    Text("%").font(.system(size: size * 0.16, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct StagePill: View {
    let stage: DealStage
    var body: some View {
        Label(stage.title, systemImage: stage.icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(stage.color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(stage.color.opacity(0.14), in: Capsule())
    }
}

struct SectionHeader: View {
    let title: String
    var trailing: String? = nil
    var body: some View {
        HStack {
            Text(title).font(.title3.weight(.bold))
            Spacer()
            if let trailing { Text(trailing).font(.subheadline).foregroundStyle(.secondary) }
        }
    }
}

/// Мерцающая «скелетон»-заглушка, пока ИИ думает.
struct ShimmerLines: View {
    var lines: Int = 3
    @State private var phase: CGFloat = -1

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<lines, id: \.self) { i in
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.15))
                    .frame(height: 12)
                    .frame(maxWidth: i == lines - 1 ? 180 : .infinity, alignment: .leading)
            }
        }
        .overlay(
            GeometryReader { geo in
                LinearGradient(colors: [.clear, .white.opacity(0.5), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width * 0.5)
                    .offset(x: phase * geo.size.width * 1.5)
            }
            .mask(
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(0..<lines, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 6)
                            .frame(height: 12)
                            .frame(maxWidth: i == lines - 1 ? 180 : .infinity, alignment: .leading)
                    }
                }
            )
        )
        .onAppear {
            withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 }
        }
    }
}

struct ThinkingDots: View {
    @State private var animate = false
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(Theme.aiGradient)
                    .frame(width: 8, height: 8)
                    .scaleEffect(animate ? 1 : 0.5)
                    .opacity(animate ? 1 : 0.4)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.2), value: animate)
            }
        }
        .onAppear { animate = true }
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(Theme.aiGradient)
            Text(title).font(.headline)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
    }
}

enum Haptics {
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func tap() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
}
