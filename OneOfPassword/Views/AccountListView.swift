//
//  AccountListView.swift
//  OneOfPassword
//
//  统一保险库列表视图
//

import SwiftUI

// MARK: - VaultListView

struct VaultListView: View {
    @StateObject private var listVM = AccountListViewModel()

    @Binding var selectedItem: VaultItem?
    let onAddItem: () -> Void
    let onDelete: (VaultItem) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // 顶部信息条。原来是 `Spacer().frame(height: 20)` —— 纯空白；
            // 再叠上 52pt 的系统标题栏安全区，中间栏顶上会空掉 80pt，
            // 在 1160 宽的窗口里就是一大条白条（用户反馈过）。
            // 现在把它顶进安全区，画成这一栏自己的身份条：图标 + 名称 + 条目计数。
            columnTitleBand

            // 头部两行：第一行「添加新条目 … 排序」，第二行搜索。
            // 两块共用同一块底色，视觉上是一整块表头。
            VStack(spacing: 0) {
                headerRow
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .padding(.bottom, 2)

                searchRow
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
            }
            .background(Color(NSColor.controlBackgroundColor))

            Divider()

            if listVM.isEmpty && listVM.searchText.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if listVM.filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary)
                    Text("无匹配结果")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
        }
        // 整栏顶进标题栏安全区：这样信息条能占住那条 52pt 的空白，
        // 下面的「添加新条目 / 排序」也就与侧边栏首行、详情列内容对齐了。
        // 不这么做的话，安全区会把整栏往下推 52pt，顶上永远留一条白。
        .ignoresSafeArea(edges: .top)
        .navigationTitle("保险库")
        // 工具栏**刻意不在这里声明**：写在 NavigationSplitView 的中间列上时，
        // macOS 26/27 会把项目渲染在该列的起始边缘（紧贴侧边栏），排不到窗口右端。
        // 「添加新条目 + 排序」因此放在列内，用 `Spacer(minLength:)` 自适应撑开（见 headerRow）。
        .alert("提示", isPresented: $listVM.showingAlert) {
            Button("确定", role: .cancel) {}
        } message: { Text(listVM.alertMessage) }
    }

    // MARK: - 顶部信息条

    /// 高度 60 = 标题栏安全区 52 + 8 的呼吸位；整栏 `ignoresSafeArea(edges: .top)`
    /// 之后这一条正好落进原来那块空白里，文字与红绿灯同一水平线。
    ///
    /// **不要改成 52**：实测高度恰好等于安全区时，SwiftUI 会把这一条整块跳过不绘制
    /// （红底和文字都看不见，但布局仍然占位），60 就正常铺满。
    /// 高度不参与下方内容的定位 —— 改大改小只影响这条留白本身，不会错位。
    private var columnTitleBand: some View {
        HStack(spacing: 6) {
            Image(systemName: "person.badge.key.fill")
                .font(.system(size: 11, weight: .semibold))
            Text("保险库")
                .font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 8)
            Text(countText)
                .font(.system(size: 11))
                .monospacedDigit()
        }
        .foregroundColor(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 60)
        // 这一条本来就是标题栏，按住能拖窗口
        .windowDragArea()
        .help("按住可拖动窗口")
    }

    private var countText: String {
        let n = listVM.filteredItems.count
        if !listVM.searchText.isEmpty { return "匹配 \(n) 项" }
        return n == 0 ? "暂无条目" : "\(n) 个条目"
    }

    // MARK: - 头部（搜索 / 排序）

    /// 头部第一行：「添加新条目」贴左、排序下拉贴右，中间是**透明弹簧**。
    ///
    /// 为什么不用工具栏（2026-11-30 实测结论，别再试回去）：
    /// 本应用是 `.windowStyle(.hiddenTitleBar)`，macOS 26/27 会把工具栏项集中排在
    /// 侧边栏右侧，`.primaryAction` 不生效；唯一的绕法是挂到详情列 + 显式插
    /// `ToolbarSpacer`，但那样按钮会飘到**详情列上方**、跟它控制的列表脱节，看着像布局坏了。
    /// 现在改成在列内用 `Spacer` 撑开：位置永远跟着这一栏走，宽度自适应，跨版本稳定。
    ///
    /// 两个控件高度都是 28（`AppMetrics.ghostButtonHeight` / `dropdownHeight`），
    /// 因此整行高度也是确定的 28，不会因为某台机器字体变大而错位。
    private var headerRow: some View {
        HStack(spacing: 8) {
            Button {
                onAddItem()
            } label: {
                Label("添加新条目", systemImage: "plus")
            }
            .buttonStyle(.addAction())
            .help("添加新条目（⌘N）")

            // 透明弹簧：栏变宽它就变宽，栏变窄它先收缩到 minLength，
            // 保证两个控件永远分居左右两端、且不会挤在一起。
            Spacer(minLength: 8)

            VaultSortDropdown(listVM: listVM)
        }
        .frame(height: AppMetrics.ghostButtonHeight)
    }

    /// 搜索行：整行占满。固定 22pt 高，避免 TextField 高度随系统版本变化把头部撑高。
    /// 布局按「图标在右、左侧竖线占位」：左边那根竖线当输入位（像光标），
    /// 右端才是搜索图标 —— 有输入时清空按钮排在图标左边，不抢图标的位置。
    private var searchRow: some View {
        HStack(spacing: 6) {
            // 左侧竖线：视觉上像输入光标，提示「从这里开始输入」
            RoundedRectangle(cornerRadius: 0.5)
                .fill(Color.secondary.opacity(0.28))
                .frame(width: 1, height: 13)

            TextField("搜索标题、用户名或网站…", text: $listVM.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))

            if !listVM.searchText.isEmpty {
                Button { listVM.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                        .font(.system(size: 13))
                }
                .buttonStyle(.borderless)
                .help("清空搜索")
            }

            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
                .font(.system(size: 13))
                .help("搜索标题、用户名、网站")
        }
        .frame(height: 22)
    }

    // MARK: - 空状态

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.badge.key.fill")
                .font(.system(size: 64))
                .foregroundColor(.secondary)
            Text("暂无条目")
                .font(.title2).foregroundColor(.secondary)
            Button {
                onAddItem()
            } label: {
                Label("添加新条目", systemImage: "plus")
            }
            .buttonStyle(.primary())
            Button {
                NotificationCenter.default.post(name: .menuImport, object: nil)
            } label: {
                Label("导入备份", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.secondary())
        }
        // 空状态整片空白，背景层可拖动窗口；中间两个按钮仍是正常点击
        .windowDragBackground()
    }

    // MARK: - 列表

    private var list: some View {
        List {
            ForEach(listVM.filteredItems) { item in
                VaultRow(
                    item: item,
                    isSelected: selectedItem?.id == item.id,
                    onSelect: { selectedItem = item },
                    onDelete: {
                        if selectedItem?.id == item.id { selectedItem = nil }
                        onDelete(item)
                    }
                )
            }
        }
    }
}

// MARK: - 排序下拉（窗口级工具栏用）

/// 排序下拉。抽成独立视图是为了让它能放在列表头部的任意位置（现在是第一行右端）。
///
/// 外观用面板内的 `.light` 样式：表头底色是 `controlBackgroundColor`，
/// 灰底 + 细描边落在这块底色上恰好是「同族控件」的层次，
/// 不会像放进玻璃标题栏那样显脏。
struct VaultSortDropdown: View {
    @ObservedObject var listVM: AccountListViewModel

    var body: some View {
        AppDropdown(
            title: listVM.sortOrder.rawValue,
            leading: .icon("arrow.up.arrow.down"),
            items: SortOrder.allCases,
            label: { $0.rawValue },
            isCurrent: { listVM.sortOrder == $0 },
            onPick: { listVM.sortOrder = $0 },
            style: .light,
            help: "排序：\(listVM.sortOrder.rawValue)（点击切换）"
        )
    }
}

// MARK: - VaultRow

private struct VaultRow: View {
    let item: VaultItem
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    @State private var showDeleteConfirm = false
    private let authPolicy = AuthPolicy.shared

    var body: some View {
        HStack(spacing: 12) {
            // 左侧图标
            leadingIcon

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.body).fontWeight(.medium)
                    .lineLimit(1)
                if item.type == .password {
                    Text(item.username.isEmpty ? " " : item.username)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    if let site = item.website, !site.isEmpty {
                        Text(site)
                            .font(.caption)
                            .foregroundColor(.secondary.opacity(0.7))
                            .lineLimit(1)
                    }
                } else {
                    // TOTP
                    let sub = item.totpAccountName.isEmpty ? (item.totpIssuer ?? "") : item.totpAccountName
                    if !sub.isEmpty {
                        Text(sub)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            // 右侧标记
            if item.type == .totp {
                Image(systemName: "lock.shield")
                    .foregroundColor(.green)
                    .font(.system(size: 16))
                    .help("TOTP 验证器")
            } else if item.totpKeychainId != nil {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundColor(.blue.opacity(0.7))
                    .font(.system(size: 13))
                    .help("内嵌 TOTP")
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { onSelect() }
        .listRowBackground(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
        .contextMenu {
            Button(role: .destructive) { showDeleteConfirm = true } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .confirmationDialog("删除「\(item.title)」？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除", role: .destructive) { authenticatedDelete() }
            Button("取消", role: .cancel) {}
        }
    }

    private func authenticatedDelete() {
        guard !authPolicy.requireAuthForDelete else {
            authPolicy.authenticate(reason: "验证身份后删除条目") { onDelete() }
            return
        }
        onDelete()
    }

    private var leadingIcon: some View {
        Group {
            if item.type == .totp {
                Image(systemName: "lock.shield.fill")
                    .foregroundColor(.green)
                    .font(.system(size: 18))
            } else if item.isFavorite {
                Image(systemName: "star.fill")
                    .foregroundColor(.yellow)
                    .font(.system(size: 18))
            } else {
                Image(systemName: "key.fill")
                    .foregroundColor(.blue)
                    .font(.system(size: 18))
            }
        }
        .frame(width: 28)
    }
}
