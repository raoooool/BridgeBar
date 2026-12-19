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
                Button("选择 Homebridge 目录和家庭网络", action:configure).buttonStyle(.borderedProminent)
            }
            VStack(alignment:.leading,spacing:11) {
                HStack(spacing:10) {
                    Badge(symbol:"antenna.radiowaves.left.and.right",tint:teal)
                    VStack(alignment:.leading,spacing:3) {
                        Text("HomeKit 广播").font(.headline)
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
                        Text("已发布 \(model.sent) / \(model.rows.count)")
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
    init(_ settings:Settings) { draft = settings }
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
                    Text("Homebridge 数据目录").font(.headline)
                    HStack {
                        Text(edit.draft.storage.isEmpty ? "请选择包含 config.json 的目录" : edit.draft.storage)
                            .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(edit.draft.storage)
                        Spacer()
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
            Text("仅在指定网卡和网段转发。学习时，请让电视待机，再将手机靠近 Mac，用米家开机。学习成功后才会替换原参数。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if !edit.issue.isEmpty {Text(edit.issue).foregroundStyle(.red)}
            HStack {
                Button("刷新网卡"){edit.links=Link.all()}
                Spacer()
                Button("取消",action:dismiss).keyboardShortcut(.cancelAction)
                Button("保存") {
                    guard edit.draft.configured,(try? Inventory(edit.draft.storage)) != nil else {edit.issue="请核对数据目录和两张不同的网卡";return}
                    guard edit.draft.address.isEmpty || Profile.address(edit.draft.address) != nil else {edit.issue="请填写有效的电视 MAC 地址";return}
                    if edit.draft.address.isEmpty {edit.draft.wake=false}
                    if model.apply(edit.draft) {dismiss()} else {edit.issue=model.note}
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:455)
    }
}
