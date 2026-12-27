import SwiftUI
import AppKit

private let teal = Color(red:0.035,green:0.58,blue:0.50)
private let blue = Color(red:0.20,green:0.44,blue:0.89)

private struct Wordmark: View {
    var body: some View {
        if let mark = NSImage(named: "Wordmark") {
            Image(nsImage: mark).renderingMode(.template).resizable()
                .frame(width: 95, height: 20)
                .foregroundStyle(.primary)
                .accessibilityLabel("BridgeBar")
        } else {
            Text("BridgeBar").font(.headline)
        }
    }
}

struct Badge:View {
    let symbol:String
    let tint:Color
    var body:some View {
        Image(systemName:symbol).font(.system(size:15,weight:.semibold)).foregroundStyle(tint)
            .frame(width:32,height:32).background(tint.opacity(0.12),in:RoundedRectangle(cornerRadius:10))
    }
}
struct Panel:View {
    // AppKit can retain the previous installation's icon for the whole session.
    private static let icon = Bundle.main.url(forResource: "BridgeBar", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage ?? NSImage()

    @ObservedObject var model:Model
    var configure:()->Void
    func enabled(_ key:WritableKeyPath<Settings,Bool>)->Binding<Bool> {
        Binding(get:{model.settings[keyPath:key]},set:{v in var s=model.settings;s[keyPath:key]=v;model.apply(s)})
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:9) {
                Image(nsImage:Self.icon).resizable().frame(width:36,height:36)
                VStack(alignment:.leading,spacing:2) {
                    Wordmark()
                    Text(model.preview ? "正在检测" : (model.healthy ? "服务正常" : "查看服务状态")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action:{model.resume()}) {Image(systemName:"arrow.clockwise")}.help("重新发现服务")
                Button(action:configure) {Image(systemName:"gearshape")}.help("设置")
            }.buttonStyle(.borderless)
            if !model.settings.configured {
                Button("选择服务和家庭网络", action:configure).buttonStyle(.borderedProminent)
            }
            VStack(alignment:.leading,spacing:11) {
                HStack(spacing:10) {
                    Badge(symbol:"antenna.radiowaves.left.and.right",tint:teal)
                    VStack(alignment:.leading,spacing:3) {
                        Text(model.settings.providers).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                        Text(model.discovery).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("转发",isOn:enabled(\.forwarding)).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .disabled(model.preview || !model.settings.configured)
                }
                if model.settings.configured && model.settings.forwarding {
                    HStack {
                        Text(model.settings.source)
                        Image(systemName:"arrow.right").font(.caption2)
                        Text(model.settings.lan)
                        Spacer()
                        Text("已发布 \(model.sent) / \(model.expected)")
                    }.font(.system(size:11,weight:.medium,design:.monospaced)).foregroundStyle(.secondary)
                    if !model.rows.isEmpty {
                        Divider()
                        ScrollView {
                            VStack(spacing:8) {
                                ForEach(model.rows,id:\.id) { row in
                                    HStack {
                                        Image(systemName:"circle.fill").font(.system(size:7))
                                            .foregroundStyle(model.sent == model.rows.count ? teal : Color.orange)
                                        Text(row.stableName).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        Text(String(row.port)).font(.system(.caption,design:.monospaced)).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }.frame(height:CGFloat(min(5,model.rows.count))*24-6)
                    }
                }
            }.card()
            VStack(alignment:.leading,spacing:10) {
                HStack(spacing:10) {
                    Badge(symbol:"tv",tint:blue)
                    VStack(alignment:.leading,spacing:3) {
                        Text("电视唤醒").font(.headline)
                        Text(model.channel).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("唤醒",isOn:enabled(\.wake)).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .disabled(model.preview || Profile.address(model.settings.address) == nil)
                }
                if model.settings.wake {
                    Divider()
                    HStack {
                        Text(model.radioText).foregroundStyle(.secondary)
                        Spacer()
                        if let when = model.radio.lastWake {Text(when,style:.time).monospacedDigit()}
                    }.font(.caption)
                    HStack {
                        Button {
                            model.radio.wake { _ in }
                        } label: {Label("唤醒电视",systemImage:"power").frame(maxWidth:.infinity)}
                        .buttonStyle(.borderedProminent).tint(blue)
                        .disabled(!model.radio.ready || model.radio.learning || model.radio.sending || model.preview)
                        Button {
                            if model.radio.learning {model.radio.cancelLearning()} else {model.radio.learn()}
                        } label: {Text(model.radio.learning ? "停止学习" : "学习开机").frame(maxWidth:.infinity)}
                        .disabled(model.radio.sending || model.preview)
                    }.controlSize(.large)
                }
            }.card()
            if !model.note.isEmpty {Text(model.note).font(.caption).foregroundStyle(.orange)}
            HStack {
                Toggle("登录时启动",isOn:Binding(get:{model.login},set:model.setLogin)).toggleStyle(.checkbox)
                Spacer()
                Button("退出") {NSApp.terminate(nil)}.buttonStyle(.borderless).keyboardShortcut("q")
            }.font(.callout).padding(.horizontal,3)
        }.padding(16).frame(width:352).tint(teal)
    }
}
extension View {
    func card()->some View {
        padding(14).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color(nsColor:.controlBackgroundColor).opacity(0.86),in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(.primary.opacity(0.065)))
    }
}
final class Editor:ObservableObject {
    @Published var draft:Settings
    @Published var issue = ""
    @Published var links = Link.all()
    @Published var available = [HAPService]()
    @Published var hint = ""
    private let browser = Bonjour(discoveryOnly:true)
    init(_ settings:Settings) {
        draft = settings
        browser.report = { [weak self] rows,_,text in
            self?.available = rows.map(\.service)
            self?.hint = text
        }
    }
    var candidates:[HAPService] {
        available + draft.selected.filter { saved in !available.contains { $0.id == saved.id } }
    }
    func scan() {
        browser.stop()
        available = []
        guard draft.networkConfigured else {hint = "请先选择两张不同的网卡";return}
        browser.update(draft,Inventory(homebridge:nil,selected:[]))
    }
    func stop() {browser.stop()}
    func selection(_ item:HAPService) -> Binding<Bool> {
        Binding(get:{self.draft.selected.contains { $0.matches(item) }},set:{enabled in
            var kept = self.draft.selected.filter { $0.id != item.id }
            if enabled {kept.append(item)}
            self.draft.homeAssistant = kept
        })
    }
}
struct SettingsView:View {
    @ObservedObject var model:Model
    @ObservedObject var edit:Editor
    var dismiss:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing: 9) {
                Wordmark()
                Text("设置").font(.title2.bold())
            }
            GroupBox {
                VStack(alignment:.leading,spacing:8) {
                    Text("Homebridge 数据目录（可选）").font(.headline)
                    HStack {
                        Text(edit.draft.storage.isEmpty ? "请选择包含 config.json 的目录" : edit.draft.storage)
                            .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(edit.draft.storage)
                        Spacer()
                        if !edit.draft.storage.isEmpty {
                            Button("移除"){edit.draft.storage=""}.help("仅取消使用该目录，保留原文件")
                        }
                        Button("选择…") {
                            let dialog = NSOpenPanel()
                            dialog.canChooseDirectories = true
                            dialog.canChooseFiles = false
                            dialog.allowsMultipleSelection = false
                            if dialog.runModal() == .OK,let url = dialog.url {edit.draft.storage = url.path}
                        }
                    }
                }.padding(7)
            }
            Grid(alignment:.leading,horizontalSpacing:15,verticalSpacing:12) {
                GridRow {
                    Text("来源网卡")
                    Picker("来源",selection:$edit.draft.source) {
                        ForEach(Array(Set(edit.links.map(\.name)+[edit.draft.source])).sorted(),id:\.self) {Text($0).tag($0)}
                    }.labelsHidden()
                }
                GridRow {
                    Text("家庭网络")
                    Picker("目标",selection:Binding(get:{Link(name:edit.draft.lan,network:edit.draft.network)},set:{edit.draft.lan=$0.name;edit.draft.network=$0.network})) {
                        Text("选择网卡和网段").tag(Link(name:"",network:""))
                        ForEach(edit.links.filter{$0.name != edit.draft.source},id:\.self) {Text($0.name+"   "+$0.network).tag($0)}
                    }.labelsHidden()
                }
                GridRow {
                    Text("电视 MAC 地址")
                    TextField("可选，填入后才能学习唤醒",text:$edit.draft.address)
                }
            }
            GroupBox {
                VStack(alignment:.leading,spacing:8) {
                    HStack {
                        Text("Home Assistant").font(.headline)
                        Spacer()
                        Button("重新发现"){edit.scan()}
                    }
                    Text(edit.hint).font(.caption).foregroundStyle(.secondary)
                    ScrollView {
                        VStack(alignment:.leading,spacing:6) {
                            ForEach(edit.candidates) { item in
                                let online = edit.available.contains { $0.matches(item) }
                                let previous = edit.draft.selected.first { $0.id == item.id }
                                Toggle(isOn:edit.selection(item)) {
                                    HStack {
                                        Text(item.name).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        if !online {Text("离线")}
                                        else if let previous,!previous.matches(item) {Text("端口或类型已变").foregroundStyle(.orange)}
                                        Text(String(item.port)).monospacedDigit()
                                    }
                                }.help("HomeKit ID " + item.id + " · " + String(item.category))
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(height:88)
                    Divider()
                    Toggle("启用 Home Assistant 电视唤醒通道",isOn:Binding(
                        get:{edit.draft.usesAssistantWake},set:{edit.draft.assistantWake=$0}))
                    if edit.draft.usesAssistantWake {
                        Text(Settings.assistantMailbox.path).font(.caption).textSelection(.enabled)
                            .lineLimit(2).foregroundStyle(.secondary)
                    }
                }.padding(7)
            }
            Text("仅转发所选网段内已授权的服务。列表中可能包含其他平台的配件。电视唤醒需在主面板开启，学习时请先让电视待机。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if !edit.issue.isEmpty {Text(edit.issue).foregroundStyle(.red)}
            HStack {
                Button("刷新网卡"){edit.links=Link.all();edit.scan()}
                Spacer()
                Button("取消",action:dismiss).keyboardShortcut(.cancelAction)
                Button("保存") {
                    guard edit.draft.configured else {edit.issue="请选择 HomeKit 服务或 Homebridge 目录，并核对网卡";return}
                    if !edit.draft.storage.isEmpty {
                        guard let hb = try? Inventory(edit.draft.storage) else {edit.issue="Homebridge 目录不可读，若已迁移请点移除";return}
                        let ids = Set(hb.devices.map { $0.username.uppercased() })
                        guard !edit.draft.selected.contains(where:{ids.contains($0.id)}) else {
                            edit.issue="Homebridge 配件已从目录加载，请取消重复勾选";return
                        }
                    }
                    guard edit.draft.address.isEmpty || Profile.address(edit.draft.address) != nil else {edit.issue="请填写有效的电视 MAC 地址";return}
                    if edit.draft.address.isEmpty {edit.draft.wake=false}
                    if model.apply(edit.draft) {dismiss()} else {edit.issue=model.note}
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:500)
        .onAppear {edit.scan()}
        .onChange(of:edit.draft.source){_ in edit.scan()}
        .onChange(of:edit.draft.lan){_ in edit.scan()}
        .onChange(of:edit.draft.network){_ in edit.scan()}
        .onDisappear {edit.stop()}
    }
}
