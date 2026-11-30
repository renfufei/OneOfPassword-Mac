//
//  ItemDetailView.swift
//  OneOfPassword
//
//  编辑条目（统一 VaultItem：密码 + TOTP + 自定义字段 + 便签）
//

import SwiftUI

struct ItemDetailView: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var vm: VaultListViewModel

    let item: VaultItem?
    var onDismiss: (() -> Void)? = nil
    var onSaved: ((VaultItem) -> Void)? = nil

    // 类型选择
    @State private var itemType: VaultItemType = .password

    // 基本字段（密码）
    @State private var title = ""
    @State private var username = ""
    @State private var password = ""
    @State private var website = ""
    @State private var notes = ""
    @State private var category: ItemCategory? = nil
    @State private var showPassword = false

    // 自定义字段
    @State private var customFields: [CustomField] = []
    @State private var revealedFields: Set<UUID> = []
    /// 打开编辑时的 concealed 字段明文快照（keychainId -> 值）。
    /// 只用来判断「这次到底改没改」：没改就不写，省掉一次加密文件全量落盘。
    @State private var originalConcealedFieldValues: [String: String] = [:]
    /// 本次编辑里被删掉的 concealed 字段密文 id。**删除行时不立刻删密文**，
    /// 只登记在这里，等保存时统一清理 —— 否则用户点「取消」，密文已经没了，数据就真丢了。
    @State private var pendingRemovedFieldIds: Set<String> = []

    // 便签
    @State private var vaultNotes: [VaultNote] = []
    @State private var showAddNote = false
    @State private var editingNote: VaultNote? = nil

    // TOTP 字段（主）
    @State private var totpSecret = ""
    @State private var totpIssuer = ""
    @State private var totpAccountName = ""
    @State private var totpLabel = ""
    @State private var totpDigits = 6
    @State private var totpPeriod = 30
    @State private var showTOTPSecret = false
    @State private var totpSecretCopied = false
    @State private var showScanner = false
    /// 用户是否在本次编辑里**主动**删掉了主验证器（点了垃圾桶）。
    /// 只有它为 true，才允许「secret 为空 → 删除密文」。
    /// 否则 secret 为空一律视为「读不出来」（机器密钥变化 / 解密失败），原样保留 ——
    /// 不然保存一次就会把验证器连密文一起静默清掉，不可逆。
    @State private var totpClearedByUser = false

    // 额外密码
    @State private var extraPasswords: [ExtraPassword] = []
    @State private var extraPasswordValues: [UUID: String] = [:]
    @State private var revealedPasswords: Set<UUID> = []
    /// 打开编辑时的额外密码明文快照（行 id -> 值），用途同上。
    @State private var originalExtraPasswordValues: [UUID: String] = [:]
    /// 本次编辑里被删掉的额外密码密文 id，保存时才清理（取消编辑不丢数据）。
    @State private var pendingRemovedPasswordIds: Set<String> = []

    /// 待确认的行内删除。**有内容**的密码 / 验证器 / 字段不能一点垃圾桶就消失，
    /// 先弹一次确认；空行（新建后什么都没填）直接删，不打扰。
    @State private var pendingDeletion: DeletionRequest? = nil

    // 额外验证器
    @State private var extraTOTPs: [ExtraTOTP] = []
    @State private var extraTOTPSecrets: [UUID: String] = [:]   // id -> secret（内存中明文）
    @State private var editingExtraTOTP: ExtraTOTP? = nil
    @State private var showAddExtraTOTP = false
    @State private var showEditPrimaryTOTP = false  // 编辑主 TOTP（密码条目）

    private let keychain = KeychainService.shared

    init(vm: VaultListViewModel, item: VaultItem? = nil,
         onDismiss: (() -> Void)? = nil, onSaved: ((VaultItem) -> Void)? = nil) {
        self.vm = vm
        self.item = item
        self.onDismiss = onDismiss
        self.onSaved = onSaved

        if let item = item {
            _itemType     = State(initialValue: item.type)
            _title        = State(initialValue: item.title)
            _username     = State(initialValue: item.username)
            _website      = State(initialValue: item.website ?? "")
            _notes        = State(initialValue: item.notes ?? "")
            _category     = State(initialValue: item.category ?? nil)
            _password     = State(initialValue: vm.getPassword(for: item) ?? "")
            _vaultNotes   = State(initialValue: item.vaultNotes)
            // concealed 字段：解密后填进编辑态，同时留一份明文快照 —— 保存时据此判断「改没改」，
            // 没改就完全不碰密文（省一次加密文件全量落盘）。
            var loadedFields: [CustomField] = []
            var concealedSnapshot: [String: String] = [:]
            for cf in item.customFields {
                if cf.isConcealed, let kcId = cf.concealedKeychainId,
                   let val = try? KeychainService.shared.getCustomFieldValue(keychainId: kcId) {
                    loadedFields.append(CustomField(id: cf.id, label: cf.label, value: val,
                                                    isConcealed: true, concealedKeychainId: kcId,
                                                    rawType: cf.rawType))
                    concealedSnapshot[kcId] = val
                } else {
                    loadedFields.append(cf)
                }
            }
            _customFields = State(initialValue: loadedFields)
            _originalConcealedFieldValues = State(initialValue: concealedSnapshot)
            // TOTP（主）
            _totpIssuer       = State(initialValue: item.totpIssuer ?? "")
            _totpAccountName  = State(initialValue: item.totpAccountName)
            _totpLabel        = State(initialValue: item.totpLabel)
            _totpDigits       = State(initialValue: item.totpDigits)
            _totpPeriod       = State(initialValue: item.totpPeriod)
            if let totpId = item.totpKeychainId,
               let secret = try? KeychainService.shared.getTOTPSecret(id: totpId) {
                _totpSecret = State(initialValue: secret)
            }
            // 额外密码
            _extraPasswords = State(initialValue: item.extraPasswords)
            var pwValues: [UUID: String] = [:]
            for ep in item.extraPasswords {
                if let v = try? KeychainService.shared.getPassword(id: ep.keychainId) {
                    pwValues[ep.id] = v
                }
            }
            _extraPasswordValues = State(initialValue: pwValues)
            _originalExtraPasswordValues = State(initialValue: pwValues)
            // 额外验证器
            _extraTOTPs = State(initialValue: item.extraTOTPs)
            var secrets: [UUID: String] = [:]
            for extra in item.extraTOTPs {
                if let s = try? KeychainService.shared.getTOTPSecret(id: extra.keychainId) {
                    secrets[extra.id] = s
                }
            }
            _extraTOTPSecrets = State(initialValue: secrets)
        } else {
            // 新建条目：预填标题，密码留空
            _title    = State(initialValue: "登录信息")
            _password = State(initialValue: "")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 可滚动内容区
            Form {
                if itemType == .password {
                    passwordFields
                } else {
                    totpFields
                }
            }
            .formStyle(.grouped)
            .textFieldStyle(.roundedBorder)
            .safeAreaInset(edge: .top) { Color.clear.frame(height: 20) }
        }
        .navigationTitle("编辑")
        .toolbar {
            // 同 VaultPreviewView：`.hiddenTitleBar` 窗口在 macOS 26/27 上会把工具栏项
            // 挤到侧边栏右侧，不插弹性空间的话「取消 / 保存」也会飘到中间栏上方。
            if #available(macOS 26.0, *) {
                ToolbarSpacer(.flexible)
            }
            ToolbarItem(placement: .automatic) {
                HStack(spacing: 12) {
                    Button("取消") {
                        if let onDismiss { onDismiss() } else { dismiss() }
                    }
                    .buttonStyle(.secondary())

                    Button("保存") { saveItem() }
                        .buttonStyle(.primary(disabled: saveDisabled))
                        .disabled(saveDisabled)
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .padding(.top, 20)
                .padding(.trailing, 12)
            }
        }
        .sheet(isPresented: $showAddNote) {
            VaultNoteEditorSheet(title: "新建便签") { note in
                vaultNotes.append(note)
            }
        }
        .sheet(item: $editingNote) { note in
            VaultNoteEditorSheet(title: "编辑便签", existing: note) { updated in
                if let i = vaultNotes.firstIndex(where: { $0.id == updated.id }) {
                    vaultNotes[i] = updated
                }
            }
        }
        .sheet(isPresented: $showEditPrimaryTOTP) {
            let primaryExisting: (ExtraTOTP, String)? = totpSecret.isEmpty ? nil : (
                ExtraTOTP(id: UUID(), label: totpLabel.isEmpty ? totpAccountName : totpLabel,
                          issuer: totpIssuer.isEmpty ? nil : totpIssuer,
                          accountName: totpAccountName, digits: totpDigits, period: totpPeriod,
                          keychainId: item?.totpKeychainId ?? ""),
                totpSecret
            )
            ExtraTOTPEditorSheet(existing: primaryExisting) { updated, secret in
                totpAccountName = updated.accountName
                totpIssuer = updated.issuer ?? ""
                totpLabel = updated.label
                totpDigits = updated.digits
                totpPeriod = updated.period
                totpSecret = secret
                if title.isEmpty { title = updated.issuer ?? updated.accountName }
            }
        }
        .sheet(isPresented: $showAddExtraTOTP) {
            ExtraTOTPEditorSheet(existing: nil) { newExtra, secret in
                extraTOTPs.append(newExtra)
                extraTOTPSecrets[newExtra.id] = secret
            }
        }
        .sheet(item: $editingExtraTOTP) { extra in
            ExtraTOTPEditorSheet(existing: (extra, extraTOTPSecrets[extra.id] ?? "")) { updated, secret in
                if let i = extraTOTPs.firstIndex(where: { $0.id == updated.id }) {
                    extraTOTPs[i] = updated
                }
                extraTOTPSecrets[updated.id] = secret
            }
        }
        // 行内删除的二次确认（有内容的密码 / 验证器 / 字段）
        .alert(pendingDeletion?.title ?? "",
               isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
               )) {
            Button("删除", role: .destructive) {
                // 先取出闭包再清 state：perform 里可能又会改 state，避免读到已清空的值
                let action = pendingDeletion?.perform
                pendingDeletion = nil
                action?()
            }
            Button("取消", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text(pendingDeletion?.message ?? "")
        }
    }

    // MARK: - 密码字段区块

    @ViewBuilder
    private var passwordFields: some View {
        Section("基本信息") {
            TextField("标题", text: $title)
            TextField("用户名", text: $username)
            TextField("网站", text: $website)
            TextField("备注", text: $notes)
            LabeledContent("分类") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(ItemCategory.allCases, id: \.self) { cat in
                            let selected = category == cat
                            Button(cat.displayName) { category = selected ? nil : cat }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(selected ? Color.accentColor : Color.secondary.opacity(0.12))
                                .foregroundColor(selected ? .white : .primary)
                                .clipShape(Capsule())
                                .font(.subheadline)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }

        Section("密码") {
            HStack {
                if showPassword {
                    TextField("密码", text: $password)
                } else {
                    SecureField("密码", text: $password)
                }
                Button(action: { showPassword.toggle() }) {
                    Image(systemName: showPassword ? "eye.slash" : "eye")
                }
                .buttonStyle(.iconCircle(tint: .secondary, size: 26))
            }
            // 这里**不能**写 `ForEach($extraPasswords)`：绑定式 ForEach 内部按「下标」持有
            // 每行的绑定，行内按钮再删元素时，SwiftUI 更新过程中仍会用旧下标求值一次，
            // 删掉最后一个（尤其原本只有 1 个）就必然越界 —— 表现就是点垃圾桶直接崩溃。
            // 改成值遍历（id 稳定）+ 按 id 现查 Binding，删除后 get 返回空串，不会越界。
            ForEach(extraPasswords) { ep in
                let isRevealed = revealedPasswords.contains(ep.id)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("密码备注")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextField("", text: extraPasswordLabelBinding(id: ep.id))
                        Button(role: .destructive) {
                            // 有内容（填了密码或备注）才确认；刚加的空行直接删，不打扰
                            let hasContent = !(extraPasswordValues[ep.id] ?? "").isEmpty || !ep.label.isEmpty
                            if hasContent {
                                requestDeletion(
                                    title: "删除「\(ep.label.isEmpty ? "密码" : ep.label)」？",
                                    message: "保存后这条密码会从加密库中移除。点「取消」只是放弃这次删除。"
                                ) { removeExtraPassword(id: ep.id) }
                            } else {
                                removeExtraPassword(id: ep.id)
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.iconCircle(tint: .red, size: 26))
                    }
                    HStack(spacing: 6) {
                        Text("密码")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        if isRevealed {
                            TextField("", text: extraPasswordValueBinding(id: ep.id))
                        } else {
                            SecureField("", text: extraPasswordValueBinding(id: ep.id))
                        }
                        Button {
                            if isRevealed { revealedPasswords.remove(ep.id) }
                            else { revealedPasswords.insert(ep.id) }
                        } label: {
                            Image(systemName: isRevealed ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.iconCircle(tint: .secondary, size: 26))
                    }
                }
                .padding(.vertical, 4)
            }
            if password.isEmpty {
                Button {
                    password = vm.generatePassword()
                    showPassword = true
                } label: {
                    Label("生成随机密码", systemImage: "wand.and.sparkles")
                }
                .buttonStyle(.generate())
            }
        }

        // 验证器列表（主 TOTP + 额外验证器统一展示）
        Section {
            // 主 TOTP 行（有内容时显示）
            if !totpSecret.isEmpty {
                totpRowView(
                    label: totpLabel.isEmpty ? totpAccountName : totpLabel,
                    issuer: totpIssuer.isEmpty ? nil : totpIssuer,
                    onEdit: { showEditPrimaryTOTP = true },
                    onDelete: {
                        requestDeletion(
                            title: "删除这个验证器？",
                            message: "保存后验证器密钥会从加密库中移除。点「取消」只是放弃这次删除。"
                        ) {
                            // 打标记：只有用户主动删，保存时才真的移除密文
                            totpClearedByUser = true
                            totpSecret = ""
                            totpIssuer = ""
                            totpAccountName = ""
                            totpLabel = ""
                            totpDigits = 6
                            totpPeriod = 30
                        }
                    }
                )
            }
            // 额外验证器行
            ForEach(extraTOTPs) { extra in
                totpRowView(
                    label: extra.label.isEmpty ? extra.accountName : extra.label,
                    issuer: extra.issuer,
                    onEdit: { editingExtraTOTP = extra },
                    onDelete: {
                        requestDeletion(
                            title: "删除验证器「\(extra.label.isEmpty ? extra.accountName : extra.label)」？",
                            message: "保存后该验证器密钥会从加密库中移除。点「取消」只是放弃这次删除。"
                        ) {
                            extraTOTPs.removeAll { $0.id == extra.id }
                            extraTOTPSecrets.removeValue(forKey: extra.id)
                        }
                    }
                )
            }
        } header: {
            let count = (totpSecret.isEmpty ? 0 : 1) + extraTOTPs.count
            Text("验证器\(count > 0 ? " (\(count))" : "")")
        }

        // 便签
        if !vaultNotes.isEmpty {
            Section {
                ForEach(vaultNotes) { note in
                    VaultNoteEditRow(
                        note: note,
                        onEdit: { editingNote = note },
                        onDelete: { vaultNotes.removeAll { $0.id == note.id } },
                        onTogglePin: {
                            if let i = vaultNotes.firstIndex(where: { $0.id == note.id }) {
                                vaultNotes[i].isPinned.toggle()
                            }
                        }
                    )
                }
            } header: {
                Text("便签 (\(vaultNotes.count))")
            }
        }

        // 自定义字段
        if !customFields.isEmpty {
            Section {
                // 同「额外密码」：不能用 `ForEach(customFields.indices, id: \.self)` ——
                // 下标当 id，删掉一个之后剩余行的 id 全部错位、最后一行越界，删除按钮必崩。
                ForEach(customFields) { cf in
                    let isSpecialType = cf.rawType != nil && cf.rawType != "string" && cf.rawType != "concealed"
                    HStack(spacing: 8) {
                        if isSpecialType {
                            Text(cf.label.isEmpty ? (cf.rawType ?? "字段") : cf.label)
                                .frame(maxWidth: 120, alignment: .leading)
                                .foregroundColor(.secondary)
                            Divider()
                            Text(cf.rawType ?? "")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .italic()
                            Spacer()
                        } else {
                            TextField("标签", text: customFieldBinding(id: cf.id, keyPath: \.label))
                                .frame(maxWidth: 120)
                            Divider()
                            if cf.isConcealed {
                                let isRevealed = revealedFields.contains(cf.id)
                                if isRevealed {
                                    TextField("值", text: customFieldBinding(id: cf.id, keyPath: \.value))
                                } else {
                                    SecureField("值", text: customFieldBinding(id: cf.id, keyPath: \.value))
                                }
                                Button {
                                    if isRevealed { revealedFields.remove(cf.id) }
                                    else { revealedFields.insert(cf.id) }
                                } label: {
                                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                                }
                                .buttonStyle(.iconCircle(tint: .secondary, size: 26))
                            } else {
                                TextField("值", text: customFieldBinding(id: cf.id, keyPath: \.value))
                            }
                        }
                        Button(role: .destructive) {
                            // 有内容才确认（含加密字段的明文值）；空行直接删
                            let hasContent = !cf.value.isEmpty || !cf.label.isEmpty
                            let removeField = {
                                // 同额外密码：只登记待删密文，保存时才清理（取消编辑要能还原）
                                if cf.isConcealed, let kcId = cf.concealedKeychainId {
                                    pendingRemovedFieldIds.insert(kcId)
                                }
                                revealedFields.remove(cf.id)
                                customFields.removeAll { $0.id == cf.id }
                            }
                            if hasContent {
                                requestDeletion(
                                    title: "删除字段「\(cf.label.isEmpty ? "未命名字段" : cf.label)」？",
                                    message: "保存后该字段会从条目中移除，加密字段的内容也会从加密库中删除。点「取消」只是放弃这次删除。"
                                ) { removeField() }
                            } else {
                                removeField()
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.iconCircle(tint: .red, size: 26))
                    }
                }
            } header: {
                Text("自定义字段")
            }
        }

        Section {
            // 这是一条**整行**下拉（表单里的「添加更多…」入口），与别处的紧凑下拉不同：
            // 它需要占满行宽，所以没有用 `AppDropdown`（那个是 fixedSize 的内容宽度）。
            // 但高度 / 字号 / 圆角同样从 `AppMetrics` 取 —— 旧版没有任何高度约束，
            // 文字一旦折行或系统控件变大，Section 行高就把内容裁掉了。
            Menu {
                Button {
                    let ep = ExtraPassword()
                    extraPasswords.append(ep)
                    extraPasswordValues[ep.id] = ""
                } label: {
                    Label("密码", systemImage: "key.fill")
                }
                Button {
                    if totpSecret.isEmpty {
                        showEditPrimaryTOTP = true
                    } else {
                        showAddExtraTOTP = true
                    }
                } label: {
                    Label("验证器", systemImage: "lock.shield.fill")
                }
                Divider()
                Button {
                    showAddNote = true
                } label: {
                    Label("便签", systemImage: "note.text")
                }
                Divider()
                Button {
                    customFields.append(CustomField(label: "", value: "", isConcealed: false))
                } label: {
                    Label("普通字段", systemImage: "text.alignleft")
                }
                Button {
                    customFields.append(CustomField(label: "", value: "", isConcealed: true))
                } label: {
                    Label("加密字段", systemImage: "lock.fill")
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 13))
                    Text("添加更多…")
                        .font(.system(size: AppMetrics.buttonFontSize, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundColor(.accentColor)
                .padding(.horizontal, AppMetrics.dropdownPaddingH + 2)
                .frame(height: AppMetrics.buttonHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dropdownChrome(.light, height: AppMetrics.buttonHeight)
        }
    }

    // MARK: - 验证器行（密码条目通用）

    @ViewBuilder
    private func totpRowView(label: String, issuer: String?, onEdit: @escaping () -> Void, onDelete: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label.isEmpty ? "验证器" : label)
                    .fontWeight(.medium)
                if let issuer, !issuer.isEmpty {
                    Text(issuer).font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            Button { onEdit() } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.iconCircle(tint: .secondary))
            .help("编辑验证器")
            Button(role: .destructive) { onDelete() } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.iconCircle(tint: .red))
            .help("删除验证器")
        }
    }

    // MARK: - 纯 TOTP 字段区块

    @ViewBuilder
    private var totpFields: some View {
        Section("基本信息") {
            TextField("标题（所属账户）", text: $title)
            TextField("发行者（可选）", text: $totpIssuer)
            TextField("账户名", text: $totpAccountName)
            TextField("标签（如：手机、备用）", text: $totpLabel)
        }
        Section("密钥配置") {
            totpFieldsInline
        }
    }

    // MARK: - TOTP 内联字段

    @ViewBuilder
    private var totpFieldsInline: some View {
        LabeledContent("Secret Key") {
            HStack(spacing: 6) {
                Group {
                    if showTOTPSecret {
                        TextField("", text: $totpSecret)
                    } else {
                        SecureField("", text: $totpSecret)
                    }
                }
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.plain)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(6)
                .frame(maxWidth: .infinity)

                Button { showTOTPSecret.toggle() } label: {
                    Image(systemName: showTOTPSecret ? "eye.slash" : "eye")
                }
                .buttonStyle(.iconCircle(tint: .secondary, size: 26))
                .help(showTOTPSecret ? "隐藏 Secret Key" : "显示 Secret Key")

                Button {
                    ClipboardManager.shared.copy(totpSecret)
                    totpSecretCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { totpSecretCopied = false }
                } label: {
                    Image(systemName: totpSecretCopied ? "checkmark" : "doc.on.doc")
                        .foregroundColor(totpSecretCopied ? .green : .secondary)
                }
                .buttonStyle(.iconCircle(tint: totpSecretCopied ? .green : .secondary, size: 26))
                .disabled(totpSecret.isEmpty)
            }
        }

        Stepper("验证码位数: \(totpDigits)", value: $totpDigits, in: 6...8)
        Stepper("有效期: \(totpPeriod) 秒", value: $totpPeriod, in: 15...60, step: 15)

        if totpSecret.isEmpty {
            Button {
                showScanner = true
            } label: {
                Label("扫描二维码 / 选择图片", systemImage: "qrcode.viewfinder")
            }
            .buttonStyle(.addAction())
        }
    }

    // MARK: - 行内删除确认

    /// 先弹确认、再执行删除。空行（新建后什么都没填）不必走这里。
    private func requestDeletion(title: String, message: String,
                                 perform: @escaping () -> Void) {
        pendingDeletion = DeletionRequest(title: title, message: message, perform: perform)
    }

    // MARK: - 额外密码 / 自定义字段的绑定

    /// 一行一个 id，按 id 现查绑定 —— 绝不按下标索引。
    /// 删除元素后 SwiftUI 仍可能对已消失的行求值一次；下标绑定会直接越界崩溃，
    /// 这里查不到就返回空串，安全降级。
    private func extraPasswordLabelBinding(id: UUID) -> Binding<String> {
        Binding(
            get: { extraPasswords.first(where: { $0.id == id })?.label ?? "" },
            set: { newValue in
                guard let i = extraPasswords.firstIndex(where: { $0.id == id }) else { return }
                extraPasswords[i].label = newValue
            }
        )
    }

    private func extraPasswordValueBinding(id: UUID) -> Binding<String> {
        Binding(
            get: { extraPasswordValues[id] ?? "" },
            set: { extraPasswordValues[id] = $0 }
        )
    }

    private func removeExtraPassword(id: UUID) {
        // 密文 id 只登记、**此刻不删密文**：等「保存」时才真正清理。
        // 否则用户点了垃圾桶再点「取消」，密码已经不可逆地没了。
        if let kcId = extraPasswords.first(where: { $0.id == id })?.keychainId {
            pendingRemovedPasswordIds.insert(kcId)
        }
        extraPasswordValues.removeValue(forKey: id)
        originalExtraPasswordValues.removeValue(forKey: id)
        revealedPasswords.remove(id)
        extraPasswords.removeAll { $0.id == id }
    }

    private func customFieldBinding(id: UUID, keyPath: WritableKeyPath<CustomField, String>) -> Binding<String> {
        Binding(
            get: { customFields.first(where: { $0.id == id })?[keyPath: keyPath] ?? "" },
            set: { newValue in
                guard let i = customFields.firstIndex(where: { $0.id == id }) else { return }
                customFields[i][keyPath: keyPath] = newValue
            }
        )
    }

    // MARK: - 导航标题 / 保存校验

    private var navigationTitle: String {
        guard let item else { return itemType == .totp ? "添加验证器" : "添加密码" }
        return item.type == .totp ? "编辑验证器" : "编辑条目"
    }

    private var saveDisabled: Bool {
        if title.isEmpty { return true }
        if itemType == .totp { return totpAccountName.isEmpty || totpSecret.isEmpty }
        return false
    }

    // MARK: - 保存

    private func saveItem() {
        // --- 处理自定义字段 (concealed) ---
        // `set` 本身就是 update-or-insert，**不要先 delete 再 save**：
        // 那既多一次加密文件全量落盘，又会在「写失败」时把原值弄丢。只有值真的变了才写。
        let savedFields: [CustomField] = customFields.map { cf in
            guard cf.isConcealed else { return cf }
            let kcId = cf.concealedKeychainId ?? UUID().uuidString
            if originalConcealedFieldValues[kcId] != cf.value {
                keychain.saveCustomFieldValue(keychainId: kcId, value: cf.value)
            }
            return CustomField(id: cf.id, label: cf.label, value: "",
                               isConcealed: true, concealedKeychainId: kcId, rawType: cf.rawType)
        }
        // 清理密文：两条路合并 —— 编辑中被删的行（pending，取消编辑时不生效）
        // ∪ 原条目里有、保存结果里没有的（覆盖历史脏数据 / 导入残留）
        var staleFieldIds = pendingRemovedFieldIds
        if let existing = item {
            let kept = Set(savedFields.compactMap { $0.concealedKeychainId })
            for old in existing.customFields where old.isConcealed {
                if let kcId = old.concealedKeychainId, !kept.contains(kcId) {
                    staleFieldIds.insert(kcId)
                }
            }
        }
        for kcId in staleFieldIds { keychain.deleteCustomFieldValue(keychainId: kcId) }
        pendingRemovedFieldIds.removeAll()

        // --- 处理额外密码 ---
        let savedExtraPwds: [ExtraPassword] = extraPasswords.map { ep in
            let kcId = ep.keychainId
            // 空值不写（保留原密文）；没改过也不写，少一次全量落盘
            if let val = extraPasswordValues[ep.id], !val.isEmpty,
               originalExtraPasswordValues[ep.id] != val {
                try? keychain.savePassword(id: kcId, password: val)
            }
            return ExtraPassword(id: ep.id, label: ep.label, keychainId: kcId)
        }
        // 清理密文（规则同上）
        var stalePasswordIds = pendingRemovedPasswordIds
        if let existing = item {
            let kept = Set(savedExtraPwds.map(\.keychainId))
            for old in existing.extraPasswords where !kept.contains(old.keychainId) {
                stalePasswordIds.insert(old.keychainId)
            }
        }
        for kcId in stalePasswordIds { try? keychain.deletePassword(id: kcId) }
        pendingRemovedPasswordIds.removeAll()

        let sortedNotes = vaultNotes.filter { $0.isPinned } + vaultNotes.filter { !$0.isPinned }

        // --- TOTP keychainId ---
        // 三种情况必须分清（第 ② 种以前会把验证器静默清掉）：
        //  ① secret 有值 → 正常保存 / 更新；
        //  ② secret 为空 + 原条目本来有 TOTP + 用户没点垃圾桶 → **读不出来**，
        //     原样保留：不写空串、不删密文、keychainId 也不置 nil；
        //  ③ secret 为空 + 用户主动点了垃圾桶（或原本就没有）→ 视为移除，删密文。
        let hadTOTP = item?.totpKeychainId != nil
        let totpUnreadable = hadTOTP && totpSecret.isEmpty && !totpClearedByUser
        let hasTOTP = !totpSecret.isEmpty || totpUnreadable
        let existingTotpId = item?.totpKeychainId
        let totpKeychainId: String? = hasTOTP ? (existingTotpId ?? UUID().uuidString) : nil

        // 只有确实要移除时才删密文（读不出来不算移除）
        if !hasTOTP, let oldTotpId = item?.totpKeychainId {
            keychain.deleteTOTPSecret(id: oldTotpId)
        }

        let cleanSecret = totpSecret.uppercased().replacingOccurrences(of: " ", with: "")

        // 保存额外验证器的 Keychain
        // secret 为空不能一律当「用户删了」：既有行读不出来时 `extraTOTPSecrets` 里没有这个 id，
        // 旧写法直接 compactMap 丢弃 → 保存一次就少一行，接着下面按 existing 差集把密文也删了。
        let savedExtras: [ExtraTOTP] = extraTOTPs.compactMap { extra in
            if let secret = extraTOTPSecrets[extra.id], !secret.isEmpty {
                let kcId = extra.keychainId.isEmpty ? UUID().uuidString : extra.keychainId
                let cleanedSecret = secret.uppercased().replacingOccurrences(of: " ", with: "")
                keychain.saveTOTPSecret(id: kcId, secret: cleanedSecret)
                return ExtraTOTP(id: extra.id, label: extra.label, issuer: extra.issuer,
                                 accountName: extra.accountName, digits: extra.digits,
                                 period: extra.period, keychainId: kcId)
            }
            // 既有行（原条目里按 keychainId 找得到）→ 读取失败，原样保留，密文不动
            if let existing = item,
               existing.extraTOTPs.contains(where: { $0.keychainId == extra.keychainId }) {
                return extra
            }
            // 新增但没填 secret → 丢弃（本来也没写过密文）
            return nil
        }
        // 清理已删除的额外验证器
        if let existing = item {
            let newIds = Set(savedExtras.map { $0.keychainId })
            for old in existing.extraTOTPs where !newIds.contains(old.keychainId) {
                keychain.deleteTOTPSecret(id: old.keychainId)
            }
        }

        let newItem = VaultItem(
            id: item?.id ?? UUID(),
            type: itemType,
            title: title,
            isFavorite: item?.isFavorite ?? false,
            createdAt: item?.createdAt ?? Date(),
            sourceId: item?.sourceId,
            username: itemType == .password ? username : "",
            website: itemType == .password ? (website.isEmpty ? nil : website) : nil,
            notes: itemType == .password ? (notes.isEmpty ? nil : notes) : nil,
            vaultNotes: itemType == .password ? sortedNotes : [],
            category: itemType == .password ? category : nil,
            keychainId: item?.keychainId ?? (itemType == .password ? UUID().uuidString : ""),
            customFields: itemType == .password ? savedFields : [],
            totpIssuer: hasTOTP ? (totpIssuer.isEmpty ? nil : totpIssuer) : nil,
            totpAccountName: hasTOTP ? totpAccountName : "",
            totpLabel: hasTOTP ? totpLabel : "",
            totpDigits: hasTOTP ? totpDigits : 6,
            totpPeriod: hasTOTP ? totpPeriod : 30,
            totpKeychainId: totpKeychainId,
            extraTOTPs: itemType == .password ? savedExtras : [],
            extraPasswords: itemType == .password ? savedExtraPwds : []
        )

        // 密码为空一律不写密文（传 nil = 不更新）：
        // 新建条目就是「暂无密码」；编辑既有条目时的空值，大概率是解密失败或用户只来改备注。
        // 用空串覆盖非空密文是不可逆的 —— 宁可保留原值。
        let passwordToSave: String? = (itemType == .password && !password.isEmpty) ? password : nil
        // 空 secret 一律不写（传 nil = 不更新）：totpUnreadable 时 hasTOTP 仍为 true，
        // 但 cleanSecret 是空串 —— 写下去正好把原密文覆盖成空，等于白保护。
        let totpSecretToSave: String? = cleanSecret.isEmpty ? nil : cleanSecret

        vm.saveItem(newItem, password: passwordToSave, totpSecret: totpSecretToSave)
        if let onSaved { onSaved(newItem) } else if let onDismiss { onDismiss() } else { dismiss() }
    }
}

// MARK: - 行内删除的确认请求

/// 一次待确认的删除：把「文案」和「真正要执行的动作」一起塞进 @State，
/// 视图只负责弹窗，各删除按钮只负责构造请求。
private struct DeletionRequest: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let perform: () -> Void
}

// MARK: - 便签编辑行（编辑表单内使用）

private struct VaultNoteEditRow: View {
    let note: VaultNote
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onTogglePin: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            if note.isPinned {
                Image(systemName: "pin.fill")
                    .font(.caption2).foregroundColor(.orange)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(note.displayTitle)
                    .font(.subheadline).fontWeight(.medium)
                    .lineLimit(1)
                if !note.displaySummary.isEmpty {
                    Text(note.displaySummary)
                        .font(.caption).foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button { onEdit() } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.iconCircle(tint: .secondary))
            .help("编辑便签")
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button(action: onTogglePin) {
                Label(note.isPinned ? "取消置顶" : "置顶",
                      systemImage: note.isPinned ? "pin.slash" : "pin")
            }
            Button(action: onEdit) { Label("编辑", systemImage: "pencil") }
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("删除", systemImage: "trash")
            }
        }
    }
}

// MARK: - 额外验证器编辑弹窗

struct ExtraTOTPEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    /// nil = 新增；otherwise = 编辑
    let existing: (ExtraTOTP, String)?
    let onSave: (ExtraTOTP, String) -> Void

    @State private var label = ""
    @State private var issuer = ""
    @State private var accountName = ""
    @State private var secret = ""
    @State private var digits = 6
    @State private var period = 30
    @State private var showSecret = false
    @State private var showScanner = false

    private let entryId: UUID

    init(existing: (ExtraTOTP, String)?, onSave: @escaping (ExtraTOTP, String) -> Void) {
        self.existing = existing
        self.onSave = onSave
        self.entryId = existing?.0.id ?? UUID()
        if let (extra, sec) = existing {
            _label       = State(initialValue: extra.label)
            _issuer      = State(initialValue: extra.issuer ?? "")
            _accountName = State(initialValue: extra.accountName)
            _secret      = State(initialValue: sec)
            _digits      = State(initialValue: extra.digits)
            _period      = State(initialValue: extra.period)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("标签（如：主账号）", text: $label)
                        .textFieldStyle(.roundedBorder)
                    TextField("发行者（可选）", text: $issuer)
                        .textFieldStyle(.roundedBorder)
                    TextField("账户名", text: $accountName)
                        .textFieldStyle(.roundedBorder)
                }
                Section("密钥") {
                    HStack(spacing: 6) {
                        Group {
                            if showSecret {
                                TextField("Secret Key", text: $secret)
                            } else {
                                SecureField("Secret Key", text: $secret)
                            }
                        }
                        .font(.system(.body, design: .monospaced))
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.08))
                        .cornerRadius(6)
                        Button { showSecret.toggle() } label: {
                            Image(systemName: showSecret ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.iconCircle(tint: .secondary, size: 26))
                    }
                    Stepper("验证码位数: \(digits)", value: $digits, in: 6...8)
                    Stepper("有效期: \(period) 秒", value: $period, in: 15...60, step: 15)
                    if secret.isEmpty {
                        Button {
                            showScanner = true
                        } label: {
                            Label("扫描二维码 / 选择图片", systemImage: "qrcode.viewfinder")
                        }
                        .buttonStyle(.addAction())
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(existing == nil ? "添加验证器" : "编辑验证器")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let updated = ExtraTOTP(
                            id: entryId,
                            label: label,
                            issuer: issuer.isEmpty ? nil : issuer,
                            accountName: accountName,
                            digits: digits,
                            period: period,
                            keychainId: existing?.0.keychainId ?? UUID().uuidString
                        )
                        onSave(updated, secret.uppercased().replacingOccurrences(of: " ", with: ""))
                        dismiss()
                    }
                    .disabled(secret.isEmpty)
                }
            }
            .sheet(isPresented: $showScanner) {
                QRScannerView(onParsed: { config in
                    if label.isEmpty { label = config.issuer ?? config.accountName }
                    if accountName.isEmpty { accountName = config.accountName }
                    if issuer.isEmpty { issuer = config.issuer ?? "" }
                    secret = config.secret
                    digits = config.digits
                    period = config.period
                })
            }
        }
        .frame(minWidth: 480, minHeight: 400)
    }
}
