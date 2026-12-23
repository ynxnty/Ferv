import SwiftUI

struct SidebarView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    repositories
                    work
                    activeSessions
                }
                .padding(10)
            }
            .scrollIndicators(.never)

            Divider()
            HStack(spacing: 10) {
                Avatar(initials: "AR", large: true)
                Text("Alex Rivera").font(.ui(12, .medium)).foregroundStyle(Palette.textStrong).lineLimit(1)
                Spacer()
            }
            .padding(12)
        }
    }

    private var repositories: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                SectionLabel(text: store.t("Repositories"))
                Spacer()
                Button { store.registerRepoOpen = true } label: { Image(systemName: "plus").font(.ui(11, .medium)) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.textMuted)
                    .help(store.t("Register repository"))
            }
            .padding(.horizontal, 10).padding(.bottom, 4)

            ForEach(store.repos) { repo in
                SidebarRow(icon: "folder", title: repo.name, count: store.openCount(repo: repo.id),
                           selected: store.activeRepo == repo.id) {
                    withAnimation(.easeOut(duration: 0.2)) { store.activeRepo = repo.id }
                }
            }
        }
    }

    private var work: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionLabel(text: store.t("Work")).padding(.horizontal, 10).padding(.bottom, 4)
            SidebarRow(icon: "arrow.triangle.pull", title: store.t("Pull Requests"), count: store.openCount(type: .pr),
                       selected: store.activeWorkType == .pr) {
                withAnimation(.easeOut(duration: 0.2)) { store.activeWorkType = .pr }
            }
            SidebarRow(icon: "circle.circle", title: store.t("Issues"), count: store.openCount(type: .issue),
                       selected: store.activeWorkType == .issue) {
                withAnimation(.easeOut(duration: 0.2)) { store.activeWorkType = .issue }
            }
        }
    }

    private var activeSessions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack {
                SectionLabel(text: store.t("Active Sessions"), icon: "terminal")
                Spacer()
                Text("\(store.activeSessions.count)").font(.mono(10)).foregroundStyle(Palette.textFaint)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 10).padding(.top, 4)

            ForEach(store.activeSessions) { sess in
                let focused = store.selectedItem?.id == sess.itemId && store.detailTab == .session
                Button { store.reveal(itemId: sess.itemId, tab: .session) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            HStack(spacing: 6) {
                                SessionStatusDot(status: sess.status)
                                Text("#\(sess.itemId)").font(.mono(12, .medium)).foregroundStyle(Palette.textStrong)
                            }
                            Spacer()
                            Text(sess.status == .draft ? store.t("Draft") : store.profile(sess.profileId).binary)
                                .font(.mono(10)).foregroundStyle(Palette.textMuted)
                        }
                        Text(sess.branch).font(.mono(10)).foregroundStyle(Palette.textMuted).lineLimit(1)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(focused ? Palette.borderStrong : .clear))
                }
                .buttonStyle(RowButtonStyle(selected: false))
                .background(RoundedRectangle(cornerRadius: 6).fill(focused ? Palette.surfaceRaised : .clear))
                .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: store.activeSessions.map(\.id))
    }
}

struct SidebarRow: View {
    let icon: String
    let title: String
    let count: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.ui(11)).frame(width: 14)
                Text(title).font(.ui(12, .medium)).lineLimit(1)
                Spacer()
                Text("\(count)").font(.mono(11)).foregroundStyle(Palette.textMuted).contentTransition(.numericText())
            }
            .foregroundStyle(selected ? Palette.text : Palette.textMuted)
            .padding(.horizontal, 10)
            .frame(height: 28)
        }
        .buttonStyle(RowButtonStyle(selected: selected))
    }
}
