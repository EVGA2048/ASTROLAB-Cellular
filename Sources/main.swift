import SwiftUI
import AppKit
import Foundation

let blue = Color(red:0.13,green:0.28,blue:0.82)
let usb = "AT+QCFG=\"usbnet\""
let pref = "AT+QNWPREFCFG=\"mode_pref\""
let lte = "AT+QNWPREFCFG=\"lte_band\""
let nr = "AT+QNWPREFCFG=\"nr5g_band\""
let nat = "AT+QCFG=\"nat\""
let modeNames = [1:"ECM",2:"MBIM",3:"RNDIS",5:"NCM"]
let modeHelp = [1:"USB Ethernet · macOS / Linux",2:"Mobile Broadband · Windows / Linux",3:"Remote NDIS · Windows / Linux",5:"Network Control Model · Linux"]
let queries = ["ATI",usb,"AT+CFUN?","AT+CPIN?","AT+CSQ","AT+CESQ","AT+QNWINFO","AT+COPS?","AT+CEREG?","AT+C5GREG?","AT+CGSN","AT+CIMI","AT+QCCID","AT+CNUM","AT+CGDCONT?","AT+CGPADDR","AT+QENG=\"servingcell\"",pref,lte,nr,nat,"AT+QNETDEVCTL?","AT+CLCC","AT+QPCMV?"]
let live = [usb,"AT+CFUN?","AT+CPIN?","AT+CSQ","AT+CESQ","AT+QNWINFO","AT+CEREG?","AT+C5GREG?","AT+CGPADDR","AT+QENG=\"servingcell\"","AT+COPS?","AT+CIMI","AT+QCCID","AT+CNUM","AT+QNETDEVCTL?","AT+CLCC","AT+QPCMV?"]
func lines(_ s:String)->[String]{s.components(separatedBy:.newlines).map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{ !$0.isEmpty }}
func value(_ s:String,_ p:String)->String{guard let a=lines(s).first(where:{$0.hasPrefix(p)})else{return ""};return String(a.dropFirst(p.count)).trimmingCharacters(in:.whitespaces)}
func fields(_ s:String)->[String]{s.split(separator:",",omittingEmptySubsequences:false).map{$0.trimmingCharacters(in:CharacterSet.whitespaces.union(CharacterSet(charactersIn:"\"")))}}
func clean(_ s:String)->[String]{lines(s).filter{ !$0.hasPrefix("AT") && $0 != "OK" && !$0.contains("ERROR") }}
func ok(_ s:String)->Bool{lines(s).last=="OK"}
struct Reply:Sendable{var values:[String:String]=[:];var error=""}
enum Transport {
 static func run(_ cmds:[String],payload:String?=nil,textMode:Bool=false)->Reply{
  guard let url=Bundle.main.url(forResource:"wwanctl",withExtension:nil)else{return Reply(error:"USB 通信组件缺失")}
  let p=Process();p.executableURL=url;p.arguments=payload == nil ? cmds:[textMode ? "--sms-text":"--sms"]+cmds
  let pipe=Pipe();p.standardOutput=pipe;p.standardError=pipe
  let input=Pipe();if payload != nil{p.standardInput=input};do{try p.run()}catch{return Reply(error:error.localizedDescription)};if let payload=payload{input.fileHandleForWriting.write(Data((payload+"\n").utf8));try? input.fileHandleForWriting.close()}
  let s=String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self);p.waitUntilExit()
  var r=Reply()
  for(i,c) in cmds.enumerated(){guard let a=s.range(of:"<<<\(i)>>>")else{continue};r.values[c]=String(s[a.upperBound...]).components(separatedBy:"<<<").first?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""}
  if p.terminationStatus != 0 {r.error=lines(s).last ?? "USB 通信失败"}
  return r
 }
}
struct Change:Identifiable{let id=UUID();let title:String;let detail:String;let commands:[String];var reload=true;var smsPayload:String?=nil;var smsStorage:String?=nil;var draft:SendDraft?=nil;var localClear:String?=nil;var rebootOffer=false}
@MainActor final class Store:ObservableObject{
 @Published var raw:[String:String]=[:]
 @Published var busy=false
 @Published var connected=false
 @Published var reveal=false
 @Published var automatic=true
 @Published var error=""
 @Published var status=""
 @Published var log=""
 @Published var updated:Date?
 @Published var pending:Change?
 @Published var activeUSBMode:Int?
 @Published var usbModePending=false
 @Published var rebooting=false
 @Published var usbModeNote=""
 @Published var mode=2
 @Published var radio=1
 @Published var natValue=0
 @Published var cid=1
 @Published var dialCID=2
 @Published var reconnect=true
 @Published var networkPref="AUTO"
 @Published var lteBands=""
 @Published var nrBands=""
 @Published var apn=""
 @Published var pdp="IPV4V6"
 @Published var command="AT"
 @Published var pin=""
 @Published var smsNumber=""
 @Published var smsText=""
 @Published var smsStorage="ME"
 @Published var smsStorageLoaded=""
 @Published var messages:[SMSItem]=[]
 @Published var callNumber=""
 @Published var smsMethod="auto"
 @Published var inbox:[MessageRow]=[]
 @Published var sent:[MessageRow]=[]
 @Published var selectedPeer=""
 @Published var searchText=""
 @Published var smsDiagnostic=""
 @Published var smsResult=""
 @Published var smsLoaded=false
 @Published var newSMS:[MessageArrival]=[]
 @Published var notificationDraft:SendDraft?
 var inboxTracker=InboxTracker()
 var messageDrafts:[String:String]=[:]
 @Published var callHistory:[CallRecord]=[]
 @Published var callResult=""
 @Published var callDiagnostic=""
 @Published var simKey=""
 @Published var lastCallSignature=""
 @Published var lastInboxPoll:Date = .distantPast
 @Published var polling=false
 var currentMode:Int?{activeUSBMode}
 var cfun:String{value(raw["AT+CFUN?"] ?? "","+CFUN:")}
 var sim:String{let s=raw["AT+CPIN?"] ?? "";if cfun=="0"{return "射频关闭 · SIM 状态未确认"};if s.contains("+CME ERROR: 10"){return "未检测到 SIM"};let v=value(s,"+CPIN:");return ["READY":"就绪","SIM PIN":"需要 PIN","SIM PUK":"需要 PUK"][v] ?? (v.isEmpty ? "未知":v)}
 var signal:Int?{guard let n=Int(fields(value(raw["AT+CSQ"] ?? "","+CSQ:")).first ?? ""),(0...31).contains(n)else{return nil};return n}
 var network:String{let v=value(raw["AT+QNWINFO"] ?? "","+QNWINFO:");return v.isEmpty ? "—":v}
 var firmware:String{clean(raw["ATI"] ?? "").first(where:{$0.hasPrefix("Revision:")})?.replacingOccurrences(of:"Revision: ",with:"") ?? "—"}
 var rsrp:String{let r=fields(value(raw["AT+QENG=\"servingcell\""] ?? "","+QENG:"));if r.count>13,r[2]=="NR5G-SA",let n=Int(r[12]),(-156 ... -31).contains(n){return "\(n) dBm"};let a=fields(value(raw["AT+CESQ"] ?? "","+CESQ:"));guard a.count>5,let n=Int(a[5]),(0...97).contains(n)else{return "—"};return n==0 ? "< -140 dBm":n==97 ? "≥ -44 dBm":"\(n-141) dBm"}
 func idValue(_ c:String)->String{let d=(clean(raw[c] ?? "").first ?? "").filter(\.isNumber);return d.isEmpty ? "—":reveal ? d:String(repeating:"•",count:max(0,d.count-4))+d.suffix(4)}
 var phone:String{let a=fields(value(raw["AT+CNUM"] ?? "","+CNUM:"));guard a.count>1,!a[1].isEmpty else{return "SIM 未提供号码"};return reveal ? a[1]:"••••"+a[1].suffix(4)}
 func read(_ full:Bool=true,background:Bool=false)async{
  guard !busy && !polling else{return};if background{polling=true}else{busy=true};defer{if background{polling=false}else{busy=false}};error=""
  let cmds=full ? queries:live
  let result=await Task.detached{(Transport.run(cmds),USBModeProbe.detect())}.value
  let r=result.0
  if !r.error.isEmpty{error=r.error;connected=false;activeUSBMode=nil;raw=[:];messages=[];smsStorageLoaded="";inbox=[];sent=[];callHistory=[];simKey="";selectedPeer="";smsLoaded=false;resetMessageAlerts();return}
  raw.merge(r.values){_,b in b};connected=true;activeUSBMode=result.1;if let a=activeUSBMode,let c=configuredMode{usbModePending=a != c;if !usbModePending && !usbModeNote.isEmpty && !rebooting{usbModeNote=""}};updated=Date();syncSIM();trackCalls();if !telephonyReady{messages=[];smsStorageLoaded="";inbox=[];smsLoaded=false}
  if full{
   if let n=configuredMode{mode=n}
   if let n=Int(cfun){radio=n}
   let p=fields(value(raw[pref] ?? "","+QNWPREFCFG:")).last ?? "";if !p.isEmpty{networkPref=p}
   lteBands=fields(value(raw[lte] ?? "","+QNWPREFCFG:")).last ?? ""
   nrBands=fields(value(raw[nr] ?? "","+QNWPREFCFG:")).last ?? ""
   if let n=Int(fields(value(raw[nat] ?? "","+QCFG:")).last ?? ""){natValue=n}
   let a=fields(value(raw["AT+CGDCONT?"] ?? "","+CGDCONT:"));if a.count>2,let n=Int(a[0]){cid=n;pdp=a[1];apn=a[2]}
  }
 }
 func ask(_ t:String,_ d:String,_ c:[String],reload:Bool=true){pending=Change(title:t,detail:d,commands:c,reload:reload)}
 func apply(_ change:Change)async{
  while polling{if Task.isCancelled{return};try? await Task.sleep(nanoseconds:50_000_000)}
  if change.commands==["AT+CFUN=1,1"]{await rebootModule();return}
  if let clear=change.localClear{if clear=="sent"{sent=[]}else{callHistory=[]};persistHistory();return}
  if let d=change.draft{await sendMessage(number:d.number,body:d.body,method:d.method);return}
  if let storage=change.smsStorage,let cmd=change.commands.first{await smsOperation(cmd,storage:storage,payload:change.smsPayload);return}
  guard !busy && !polling else{return};busy=true;error="";status=""
  let callStart=change.commands.contains(where:{$0.hasPrefix("ATD") || $0=="ATA"})
  if callStart{let c="AT+QPCMV=1,2";let r=await Task.detached{Transport.run([c])}.value;if !ok(r.values[c] ?? ""){callDiagnostic="UAC 启用失败："+(r.values[c] ?? r.error)}}
  for c in change.commands{
   let r=await Task.detached{Transport.run([c])}.value
   let s=r.values[c] ?? ""
   let secret=c.hasPrefix("AT+CPIN=")
   log += "\n> "+(secret ? "AT+CPIN=••••":c)+"\n"+(secret ? (ok(s) ? "OK":"PIN 操作失败"):s)+"\n"
   if log.count>40000{log=String(log.suffix(40000))}
   if !r.error.isEmpty || !ok(s){if c.hasPrefix("ATD") || c=="ATA" || c=="ATH"{callResult="操作失败";callDiagnostic=s+"\n"+r.error};error=(c=="AT+CFUN=1,1" ? "重启响应中断，请重新连接确认。":r.error.isEmpty ? (secret ? "PIN 操作失败":s):r.error);busy=false;return}
  }
  status="\(change.title)：指令执行成功";busy=false
  if change.commands.contains(where:{$0.hasPrefix("ATD") || $0=="ATA" || $0=="ATH"}){callResult=change.title+"指令已接受";await pollCalls();return}
  if change.reload{await read()}
 }
}
struct Action:View{
 let title:String;var primary=false;var disabled=false;let action:()->Void
 var body:some View{Group{if primary{Button(title,action:action).buttonStyle(.borderedProminent).tint(blue)}else{Button(title,action:action).buttonStyle(.bordered)}}.controlSize(.regular).disabled(disabled)}
}
struct SectionBox<Content:View>:View{
 let title:String;@ViewBuilder var content:Content
 var body:some View{VStack(alignment:.leading,spacing:10){Text(title).font(.system(size:13,weight:.semibold));Divider();content}.frame(maxWidth:.infinity,alignment:.leading)}
}
struct KV:View{let key:String;let val:String;var body:some View{HStack(alignment:.firstTextBaseline,spacing:20){Text(key).foregroundStyle(.secondary).frame(minWidth:100,alignment:.leading);Spacer(minLength:0);Text(val.isEmpty ? "—":val).textSelection(.enabled).multilineTextAlignment(.trailing)}.font(.system(size:13)).frame(minHeight:22)}}
struct Corner:Shape{func path(in r:CGRect)->Path{var p=Path();p.move(to:CGPoint(x:r.maxX,y:r.minY));p.addLine(to:CGPoint(x:r.maxX,y:r.maxY));p.addLine(to:CGPoint(x:r.minX,y:r.maxY));p.closeSubpath();return p}}
struct Root:View{
 @StateObject var m=Store()
 @StateObject var audio=CallAudio()
 @StateObject var traffic=TrafficMonitor()
 @StateObject var notifications=CallNotifications()
 @AppStorage("smsNotificationPreviews") var smsPreviews=false
 @State var recordConfirm=false
 @State var page=0
 let pages=[("概览","rectangle.grid.2x2"),("USB 接口","cable.connector"),("蜂窝网络","antenna.radiowaves.left.and.right"),("SIM 与设备","simcard"),("短信","envelope"),("通话","phone"),("AT 终端","terminal")]
 var locked:Bool{m.busy || m.rebooting || !m.connected}
 var body:some View{
 HStack(spacing:0){
 VStack(alignment:.leading,spacing:0){
  HStack(spacing:9){if let u=Bundle.main.url(forResource:"AppIcon",withExtension:"icns"),let img=NSImage(contentsOf:u){Image(nsImage:img).resizable().frame(width:36,height:36)};VStack(alignment:.leading,spacing:2){Text("Cellular").font(.system(size:16,weight:.semibold));Text("ASTROLAB").font(.system(size:9,weight:.medium)).tracking(1.4).foregroundStyle(.secondary)};Spacer(minLength:0)}.padding(.horizontal,14).padding(.vertical,16)
  ForEach(pages.indices,id:\.self){i in if i==4 || i==6{Divider().padding(.horizontal,14).padding(.vertical,8)};Button{page=i}label:{HStack(spacing:11){Image(systemName:pages[i].1).frame(width:22);Text(pages[i].0).font(.system(size:13,weight:page==i ? .semibold:.regular));Spacer(minLength:0);if i==4 && !m.newSMS.isEmpty{Text("\(m.newSMS.count)").font(.system(size:11,weight:.medium)).monospacedDigit().foregroundStyle(.secondary)}}.foregroundStyle(page==i ? blue:Color.primary)}.buttonStyle(NavItemStyle(selected:page==i)).accessibilityAddTraits(page==i ? .isSelected:[]).padding(.vertical,1)}

  Spacer()
  Text("ASTROLAB / node0").font(.system(size:10)).foregroundStyle(.secondary).padding(15)
 }.frame(width:182).background(Color(nsColor:.windowBackgroundColor))
 Divider()
 VStack(spacing:0){
  HStack(spacing:12){Text(pages[page].0).font(.system(size:15,weight:.semibold));Spacer();if m.busy{ProgressView().controlSize(.small)};Toggle("自动刷新",isOn:$m.automatic).toggleStyle(.checkbox).font(.system(size:12));Button{Task{if page==4{await m.refreshInbox()}else if page==5{await m.pollCalls()}else{await m.read()}}}label:{Image(systemName:"arrow.clockwise").frame(width:20,height:20)}.buttonStyle(.borderless).disabled(m.busy).help("刷新")}.padding(.horizontal,22).frame(height:44)

  Divider()
  incomingBubble
  smsBubble
  if page==4{smsPage.frame(maxWidth:.infinity,maxHeight:.infinity)}else{ScrollView{VStack(alignment:.leading,spacing:17){
   if !m.error.isEmpty{Text(m.error).font(.system(size:12)).foregroundStyle(.red).textSelection(.enabled)}
   if !m.status.isEmpty{Text(m.status).font(.system(size:11)).foregroundStyle(.secondary)}
   switch page{case 0:overview;case 1:usbPage;case 2:networkPage;case 3:simPage;case 4:smsPage;case 5:callPage;default:terminalPage}
  }.padding(.horizontal,30).padding(.vertical,24).frame(maxWidth:850).frame(maxWidth:.infinity,alignment:.center)}}
  Divider()
  statusBar

 }.frame(minWidth:650,maxWidth:.infinity).background(Color(nsColor:.textBackgroundColor))
 }.frame(minWidth:900,minHeight:660).tint(blue)
 .task{await traffic.run()}
 .task{
  notifications.onAction={action,call in
   if action=="ACCEPT_CALL"{await respondToIncoming(call,accept:true)}
   else if action=="REJECT_CALL"{await respondToIncoming(call,accept:false)}
   else if action=="com.apple.UNNotificationDefaultActionIdentifier"{page=5}
  }
  notifications.onSMS={action,event,text in await respondToSMS(action,event:event,text:text)}
  await notifications.configure()
  await notifications.update(m.incomingCall)
 }
 .onChange(of:m.smsNumber){_ in clearVisibleSMS()}
 .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in clearVisibleSMS()}
 .onChange(of:m.newSMS){_ in Task{await dispatchSMSAlerts()}}
 .onChange(of:m.simKey){_ in notifications.clearSMS(Array(notifications.smsEvents.values));m.notificationDraft=nil}
 .onChange(of:m.incomingCall){_ in Task{await notifications.update(m.incomingCall)}}
 .onDisappear{notifications.invalidate();notifications.onAction=nil;notifications.onSMS=nil;notifications.clearSMS(Array(notifications.smsEvents.values));audio.stop()}
 .task{audio.refresh();await m.read();var tick=0;while !Task.isCancelled{try? await Task.sleep(nanoseconds:1_500_000_000);if Task.isCancelled{break};tick+=1;if !m.busy && !m.polling && !m.rebooting{if m.telephonyReady{await m.pollCalls();await autoCallAudio()};if m.automatic && m.pending==nil && m.incomingCall==nil && m.calls.isEmpty && tick%6==0{await m.read(!m.connected,background:true);audio.refresh()};if audio.running && (!m.connected || (ok(m.raw["AT+CLCC"] ?? "") && m.calls.isEmpty)){audio.stop()};if m.pending==nil && m.incomingCall==nil && m.calls.isEmpty && m.telephonyReady && Date().timeIntervalSince(m.lastInboxPoll)>8{await m.refreshInbox(quiet:true)}}}}
 .onChange(of:m.status){message in if !message.isEmpty{Task{try? await Task.sleep(nanoseconds:3_000_000_000);if m.status==message{m.status=""}}}}
 .onChange(of:m.connected){connected in if !connected{audio.stop()}}
 .onChange(of:m.calls.count){n in if n==0 && ok(m.raw["AT+CLCC"] ?? ""){audio.stop();audio.attempted=false}else if n>0{Task{await autoCallAudio()}}}
 .onChange(of:page){p in if p==4{clearVisibleSMS();Task{await m.refreshInbox()}};if p==5{audio.refresh();Task{await m.pollCalls()}}}
 .alert(item:$m.pending){c in Alert(title:Text(c.title),message:Text(c.detail),primaryButton:.default(Text(c.rebootOffer ? "立即重启":c.draft != nil ? "发送":c.title=="拨号" ? "拨号":"应用")){Task{await m.apply(c)}},secondaryButton:.cancel(Text(c.rebootOffer ? "稍后":"取消")))}
 }
 var overview:some View{quietOverview}
 var usbPage:some View{quietUSB}
 var networkPage:some View{quietNetwork}
 var simPage:some View{
 VStack(alignment:.leading,spacing:26){
 SectionBox(title:"SIM"){KV(key:"状态",val:m.sim);KV(key:"ICCID",val:m.idValue("AT+QCCID"));KV(key:"IMSI",val:m.idValue("AT+CIMI"));KV(key:"号码",val:m.phone);Toggle("显示完整识别号码",isOn:$m.reveal).toggleStyle(.checkbox);if m.sim=="需要 PIN"{SecureField("SIM PIN",text:$m.pin);Action(title:"解锁 SIM",disabled:locked || !(4...8).contains(m.pin.count) || !m.pin.allSatisfy{$0.isASCII && $0.isNumber}){let p=m.pin;m.pin="";m.ask("解锁 SIM","输入错误 PIN 会消耗剩余尝试次数。",["AT+CPIN=\"\(p)\""])}}}
 SectionBox(title:"设备识别"){KV(key:"IMEI",val:m.idValue("AT+CGSN"));imeiBlock;KV(key:"制造商",val:"Quectel");KV(key:"固件",val:m.firmware);KV(key:"USB ID",val:"2C7C : 0900")}
 }
 }
 var terminalPage:some View{
 VStack(alignment:.leading,spacing:12){
 HStack{TextField("AT",text:$m.command).font(.system(size:13,design:.monospaced)).textFieldStyle(.roundedBorder);Action(title:"发送",primary:true,disabled:locked || !m.command.uppercased().hasPrefix("AT") || m.command.contains("\n") || m.command.contains("\r")){m.ask("发送 AT 指令",m.command,[m.command],reload:false)};Action(title:"清空"){m.log=""}}
 ScrollView{Text(m.log.isEmpty ? "AT >":m.log).font(.system(size:12,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(12)}.frame(minHeight:350).background(Color(nsColor:.controlBackgroundColor))
 }
 }
}
@main struct WWANApp:App{var body:some Scene{Window("ASTROLAB Cellular",id:"cellular-main"){Root()}.defaultSize(width:1080,height:750)}}
