import SwiftUI
import AppKit

struct SettingsLine<Content:View>:View{
 let label:String
 @ViewBuilder var content:Content
 var body:some View{
  HStack(alignment:.center,spacing:20){
   Text(label).font(.system(size:13)).frame(width:122,alignment:.leading)
   Spacer(minLength:0)
   content
  }.frame(minHeight:30)
 }
}
struct Details<Content:View>:View{
 let title:String
 @State private var expanded=false
 @ViewBuilder var content:Content
 var body:some View{
  DisclosureGroup(isExpanded:$expanded){content.padding(.top,8)}label:{Text(title).font(.system(size:12)).foregroundStyle(.secondary)}
 }
}
struct InterfaceKeyStyle:ButtonStyle{
 func makeBody(configuration:Configuration)->some View{KeySurface(configuration:configuration)}
 private struct KeySurface:View{
  let configuration:ButtonStyle.Configuration
  @State var hover=false
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  var body:some View{
   configuration.label
    .frame(maxWidth:.infinity,minHeight:56)
    .background(RoundedRectangle(cornerRadius:7).fill(Color.primary.opacity(configuration.isPressed ? 0.13:hover ? 0.08:0.035)))
    .contentShape(Rectangle())
    .onHover{hover=$0}
    .animation(reduceMotion ? nil:.easeOut(duration:0.12),value:hover)
    .animation(reduceMotion ? nil:.easeOut(duration:0.08),value:configuration.isPressed)
  }
 }
}
extension Store{
 var networkFields:[String]{fields(network)}
 var radioName:String{
  let v=networkFields.first ?? ""
  if v.contains("NR5G-SA"){return "5G SA"}
  if v.contains("NR5G"){return "5G"}
  if v.contains("LTE"){return "LTE"}
  if v.contains("WCDMA"){return "3G"}
  if v.contains("GSM"){return "2G"}
  return "—"
 }
 var registrationLabel:String{
  if !connected{return "未连接"}
  if cfun=="0" || cfun=="4"{return "射频关闭"}
  let states=["AT+CEREG?","AT+C5GREG?"].map{fields(value(raw[$0] ?? "",$0=="AT+CEREG?" ? "+CEREG:":"+C5GREG:")).dropFirst().first ?? ""}
  if states.contains("5"){return "漫游"}
  if states.contains("1"){return "已注册"}
  if states.contains("3"){return "注册被拒绝"}
  if states.contains("2"){return "搜索网络"}
  return "未注册"
 }
 var operatorName:String{
  let a=fields(value(raw["AT+COPS?"] ?? "","+COPS:"))
  return a.count>2 && !a[2].isEmpty ? a[2] : networkFields.count>1 ? networkFields[1]:"—"
 }
 var signalDisplay:String{
  if rsrp != "—"{return rsrp}
  if let s=signal{return s==0 ? "≤ −113 dBm":s==31 ? "≥ −51 dBm":"\(-113+2*s) dBm"}
  return "—"
 }
 var addresses:String{
  let a=fields(value(raw["AT+CGPADDR"] ?? "","+CGPADDR:")).dropFirst().filter{!$0.isEmpty && $0 != "0.0.0.0" && $0 != "::"}
  return a.isEmpty ? "—":a.joined(separator:", ")
 }
 var canDial:Bool{telephonyReady && !busy && !rebooting && SMSCodec.validNumber(effectiveCall) && ok(raw["AT+CLCC"] ?? "") && calls.isEmpty}
}
extension Root{
 var quietOverview:some View{
  VStack(alignment:.leading,spacing:26){
   HStack(alignment:.center,spacing:16){
    if let url=Bundle.main.url(forResource:"AppIcon",withExtension:"icns"),let img=NSImage(contentsOf:url){Image(nsImage:img).resizable().interpolation(.high).frame(width:64,height:64)}
    VStack(alignment:.leading,spacing:6){
     Text("Quectel RM500U-CNV").font(.system(size:21,weight:.semibold)).lineLimit(1)
     Text(m.connected ? m.registrationLabel+" · "+m.activeName:"未连接").font(.system(size:12)).foregroundStyle(.secondary)
    }
    Spacer()
    VStack(alignment:.trailing,spacing:4){
     HStack(alignment:.center,spacing:9){CellSignal(level:m.signalLevel).frame(width:42,height:27);Text(m.radioName).font(.system(size:21,weight:.medium))}
     Text(m.signalDisplay).font(.system(size:12)).monospacedDigit().foregroundStyle(.secondary)
    }
   }.padding(.vertical,6)
   Divider()
   TrafficView(monitor:traffic)
   SectionBox(title:"网络"){
    KV(key:"运营商",val:m.operatorName)
    KV(key:"注册状态",val:m.registrationLabel)
    KV(key:"网络制式",val:m.radioName)
    KV(key:"频段",val:m.networkFields.count>2 ? m.networkFields[2]:"—")
    KV(key:"IP 地址",val:m.addresses)
   }
   SectionBox(title:"设备"){
    KV(key:"USB 协议",val:m.activeName)
    if m.modeNeedsRestart{KV(key:"待生效协议",val:m.configuredName)}
    KV(key:"SIM",val:m.sim)
    KV(key:"固件版本",val:m.firmware)
    KV(key:"IMEI",val:m.idValue("AT+CGSN"))
   }
   Details(title:"网络诊断"){
    KV(key:"LTE 注册",val:value(m.raw["AT+CEREG?"] ?? "","+CEREG:"))
    KV(key:"5G 注册",val:value(m.raw["AT+C5GREG?"] ?? "","+C5GREG:"))
    Text(m.network).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
   }
  }
 }
 var quietUSB:some View{
  VStack(alignment:.leading,spacing:26){
   SectionBox(title:"网络接口"){
    KV(key:"当前协议",val:m.activeName)
    if m.modeNeedsRestart{KV(key:"已保存配置",val:m.configuredName)}
    Divider().padding(.vertical,4)
    VStack(spacing:0){
     ForEach([2,1,3,5],id:\.self){n in
      Button{m.mode=n}label:{
       HStack(spacing:12){
        Image(systemName:m.mode==n ? "checkmark.square.fill":"square").font(.system(size:16)).foregroundStyle(m.mode==n ? blue:.secondary)
        VStack(alignment:.leading,spacing:3){Text(modeNames[n] ?? "").font(.system(size:13,weight:.medium));Text(modeHelp[n] ?? "").font(.system(size:11)).foregroundStyle(.secondary)}
        Spacer()
        if m.activeUSBMode==n{Text("使用中").font(.system(size:11)).foregroundStyle(.secondary)}
        else if m.configuredMode==n{Text("待重启").font(.system(size:11)).foregroundStyle(blue)}
       }.padding(.horizontal,8).frame(minHeight:45).contentShape(Rectangle())
      }.buttonStyle(.plain)
      if n != 5{Divider().padding(.leading,36)}
     }
    }
    HStack{
     if m.modeNeedsRestart{Text(m.usbModeNote.isEmpty ? "重启后生效":m.usbModeNote).font(.system(size:12)).foregroundStyle(.secondary)}
     else if !m.usbModeNote.isEmpty{Text(m.usbModeNote).font(.system(size:12)).foregroundStyle(.secondary)}
     Spacer()
     if m.modeNeedsRestart{Action(title:"重启…",disabled:locked){m.pending=Change(title:"重启模块",detail:"USB 与蜂窝连接将暂时中断。",commands:["AT+CFUN=1,1"],reload:false,rebootOffer:true)}}
     Action(title:"应用",primary:true,disabled:locked || m.configuredMode==m.mode){let target=m.mode;Task{await m.applyUSBMode(target)}}
    }
   }
   SectionBox(title:"网络地址转换"){
    SettingsLine(label:"NAT"){Picker("",selection:$m.natValue){Text("直通").tag(0);Text("NAT").tag(1)}.labelsHidden().frame(width:150);Action(title:"应用",disabled:locked){m.ask("修改 NAT","可能影响 IP 地址分配。",[nat+",\(m.natValue)"])}}
    KV(key:"当前参数",val:value(m.raw[nat] ?? "","+QCFG:"))
   }
   SectionBox(title:"模块维护"){
    HStack{Text("重新初始化 USB 与蜂窝连接").font(.system(size:12)).foregroundStyle(.secondary);Spacer();Action(title:"重启…",disabled:locked){m.ask("重启模块","USB 和数据连接将暂时断开。",["AT+CFUN=1,1"],reload:false)}}
   }
  }
 }
 var quietNetwork:some View{
  VStack(alignment:.leading,spacing:26){
   SectionBox(title:"蜂窝网络"){
    SettingsLine(label:"射频"){Text(m.cfun=="1" ? "开启":m.cfun=="0" || m.cfun=="4" ? "关闭":"—").foregroundStyle(.secondary).font(.system(size:12));Action(title:m.cfun=="1" ? "关闭…":"开启",disabled:locked || m.cfun.isEmpty){if m.cfun=="1"{m.ask("关闭射频","蜂窝网络将断开。",["AT+CFUN=0"])}else{m.ask("启用射频","模块将搜索网络。",["AT+CFUN=1"])}}}
    SettingsLine(label:"首选网络"){Picker("",selection:$m.networkPref){ForEach(["AUTO","WCDMA","LTE","NR5G","NR5G-SA","NR5G-NSA"],id:\.self){Text($0=="AUTO" ? "自动":$0).tag($0)}}.labelsHidden().frame(width:150);Action(title:"应用",disabled:locked){m.ask("修改网络制式","可能中断连接。",[pref+",\(m.networkPref)"])}}
   }
   SectionBox(title:"接入点"){
    SettingsLine(label:"PDP Context"){Stepper("\(m.cid)",value:$m.cid,in:1...8).fixedSize()}
    SettingsLine(label:"APN"){TextField("自动",text:$m.apn).textFieldStyle(.roundedBorder).frame(maxWidth:270)}
    SettingsLine(label:"地址类型"){Picker("",selection:$m.pdp){ForEach(["IP","IPV6","IPV4V6"],id:\.self){Text($0).tag($0)}}.labelsHidden().frame(width:150)}
    HStack{Spacer();Action(title:"应用",disabled:locked || m.apn.count>100 || !m.apn.allSatisfy{$0.isASCII && ($0.isLetter || $0.isNumber || ".-_".contains($0))}){m.ask("修改 APN","写入选定 PDP Context。",["AT+CGDCONT=\(m.cid),\"\(m.pdp)\",\"\(m.apn)\""])}}
   }
   SectionBox(title:"数据连接"){
    SettingsLine(label:"PDP Context"){Stepper("\(m.dialCID)",value:$m.dialCID,in:1...8).fixedSize()}
    SettingsLine(label:"自动重连"){Toggle("",isOn:$m.reconnect).labelsHidden().toggleStyle(.checkbox)}
    HStack{if m.currentMode==2{Text("MBIM 由主机管理").font(.system(size:11)).foregroundStyle(.secondary)};Spacer();Action(title:"开机拨号",disabled:locked || m.currentMode==2 || m.cfun != "1"){m.ask("开机自动拨号","保存自动拨号设置，可能产生流量费用。",["AT+QNETDEVCTL=\(m.dialCID),3,\(m.reconnect ? 1:0)"])};Action(title:"断开",disabled:locked || m.currentMode==2){m.ask("断开连接","停止选定 Context。",["AT+QNETDEVCTL=\(m.dialCID),2,0"])};Action(title:"连接",primary:true,disabled:locked || m.currentMode==2 || m.cfun != "1"){m.ask("建立连接","可能产生流量费用。",["AT+QNETDEVCTL=\(m.dialCID),1,\(m.reconnect ? 1:0)"])}}
   }
   SectionBox(title:"高级"){
    Details(title:"频段限制"){
     SettingsLine(label:"LTE"){TextField("LTE Band",text:$m.lteBands).textFieldStyle(.roundedBorder)}
     SettingsLine(label:"NR"){TextField("NR Band",text:$m.nrBands).textFieldStyle(.roundedBorder)}
     Text("频段编号以冒号分隔。").font(.system(size:11)).foregroundStyle(.secondary)
     HStack{Action(title:"恢复默认…",disabled:locked){m.ask("恢复频段","恢复默认频段列表。",["AT+QNWPREFCFG=\"all_band_reset\""])};Spacer();Action(title:"应用",disabled:locked || [m.lteBands,m.nrBands].contains(where:{$0.isEmpty || !$0.allSatisfy{$0.isASCII && ($0.isNumber || $0==":")}})){m.ask("修改频段","错误的频段限制可能导致无法注册。两项设置依次写入。",[lte+",\(m.lteBands)",nr+",\(m.nrBands)"])}}
    }
    Divider()
    Details(title:"原始网络参数"){
     Text([m.raw["AT+CGDCONT?"],m.raw["AT+QNETDEVCTL?"],m.raw["AT+QENG=\"servingcell\""]].compactMap{$0}.joined(separator:"\n\n")).font(.system(size:11,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
    }
   }
  }
 }
 var quietCall:some View{
  HStack(alignment:.top,spacing:26){
   VStack(spacing:14){
    TextField("电话号码",text:$m.callNumber).textFieldStyle(.plain).font(.system(size:27,weight:.regular)).multilineTextAlignment(.center).frame(height:50)
    Divider()
    let keys=["1","2","3","4","5","6","7","8","9","+","0","⌫"]
    let letters=["","ABC","DEF","GHI","JKL","MNO","PQRS","TUV","WXYZ","","",""]
    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:3),spacing:6){
     ForEach(Array(keys.enumerated()),id:\.offset){i,key in
      Button{
       if key=="⌫"{if !m.callNumber.isEmpty{m.callNumber.removeLast()}}
       else if key=="+"{if m.callNumber.isEmpty{m.callNumber="+"}}
       else if m.callNumber.count<25{m.callNumber+=key}
      }label:{VStack(spacing:1){if key=="⌫"{Image(systemName:"delete.left").font(.system(size:20))}else{Text(key).font(.system(size:25,weight:.regular))};if !letters[i].isEmpty{Text(letters[i]).font(.system(size:8,weight:.medium)).tracking(0.8).foregroundStyle(.secondary)}else{Text(" ").font(.system(size:8))}}.foregroundStyle(Color.primary)}.buttonStyle(InterfaceKeyStyle())
     }
    }
    HStack{
     Button{m.smsNumber=m.effectiveCall;m.selectedPeer=m.effectiveCall;page=4}label:{Image(systemName:"message").frame(width:26,height:23)}.disabled(!SMSCodec.validNumber(m.effectiveCall)).help("短信")
     Spacer()
     Button{m.ask("拨号","呼叫 "+m.effectiveCall+"。可能产生通话费用。",["ATD"+m.effectiveCall+";"],reload:false)}label:{Label("拨号",systemImage:"phone.fill").frame(minWidth:96)}.buttonStyle(.borderedProminent).tint(blue).controlSize(.large).disabled(!m.canDial)
     Spacer()
     Button{m.callNumber=""}label:{Image(systemName:"xmark").frame(width:26,height:23)}.help("清空").disabled(m.callNumber.isEmpty)
    }
    if !m.telephonyReady{Text(m.sim).font(.system(size:12)).foregroundStyle(.secondary);if m.connected && m.cfun != "1"{Action(title:"启用射频"){m.ask("启用射频","启用蜂窝网络。",["AT+CFUN=1"])}}}
   }.frame(width:252)
   Divider()
   VStack(alignment:.leading,spacing:22){
    if !m.calls.isEmpty{
     VStack(alignment:.leading,spacing:9){
      ForEach(Array(m.calls.enumerated()),id:\.offset){_,a in if a.count>2{Text(a.count>5 ? a[5]:"未知号码").font(.system(size:24,weight:.medium));Text(["0":"通话中","1":"保持","2":"拨号中","3":"对方振铃","4":"来电","5":"等待"][a[2]] ?? a[2]).font(.system(size:12)).foregroundStyle(.secondary)}}
      if !m.incoming{Button("挂断",role:.destructive){Task{await m.apply(Change(title:"挂断",detail:"",commands:["ATH"],reload:false))}}.buttonStyle(.borderedProminent).tint(.red).disabled(locked)}
     }
    }
    HStack{Text("来电通知").font(.system(size:12)).foregroundStyle(.secondary);Spacer();if notifications.authorized{Button("测试通知"){Task{await notifications.testNotification()}}.buttonStyle(.borderless)}else{Button("通知设置…"){if let url=URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension"){NSWorkspace.shared.open(url)}}.buttonStyle(.borderless)}}
    if !notifications.notificationError.isEmpty{Text(notifications.notificationError).font(.system(size:11)).foregroundStyle(.secondary)}
    if !m.callResult.isEmpty{Text(m.callResult).font(.system(size:11)).foregroundStyle(.secondary)}
    audioPanel.confirmationDialog("开始通话录音？",isPresented:$recordConfirm,titleVisibility:.visible){Button("开始录音"){audio.record()};Button("取消",role:.cancel){}} message:{Text("将在本机保存双轨音频。请确认已取得必要同意。")}
    SectionBox(title:"近期通话"){
     if m.callHistory.isEmpty{Text("无通话记录").font(.system(size:13)).foregroundStyle(.secondary).padding(.vertical,12)}
     ForEach(m.callHistory.prefix(20)){item in
      HStack(spacing:10){
       Image(systemName:item.kind=="来电" ? "phone.arrow.down.left":"phone.arrow.up.right").foregroundStyle(.secondary).frame(width:18)
       Button{m.callNumber=item.number}label:{VStack(alignment:.leading,spacing:3){Text(item.number).font(.system(size:13,weight:.medium));Text(item.date.formatted(date:.abbreviated,time:.shortened)).font(.system(size:11)).foregroundStyle(.secondary)}.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())}.buttonStyle(.plain).disabled(!SMSCodec.validNumber(SMSCodec.normalized(item.number)))
       Button{m.smsNumber=item.number;m.selectedPeer=item.number;page=4}label:{Image(systemName:"message").frame(width:20,height:24)}.buttonStyle(.borderless).disabled(!SMSCodec.validNumber(SMSCodec.normalized(item.number))).help("短信")
      }
      Divider()
     }
     if !m.callHistory.isEmpty{HStack{Spacer();Action(title:"清除记录…"){m.pending=Change(title:"清除通话记录",detail:"删除本机保存的通话记录。",commands:[],reload:false,localClear:"calls")}}}
    }

    if !m.callDiagnostic.isEmpty{Details(title:"通话诊断"){Text(m.callDiagnostic).font(.system(size:11,design:.monospaced)).textSelection(.enabled)}}
   }.frame(maxWidth:.infinity,alignment:.topLeading)
  }
 }
}
