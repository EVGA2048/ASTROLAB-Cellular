import SwiftUI
import AppKit

struct NavItemStyle:ButtonStyle{
 let selected:Bool
 func makeBody(configuration:Configuration)->some View{NavSurface(configuration:configuration,selected:selected)}
}
private struct NavSurface:View{
 let configuration:ButtonStyle.Configuration
 let selected:Bool
 @State private var hovered=false
 @Environment(\.accessibilityReduceMotion) var reduceMotion
 var body:some View{
  configuration.label
   .padding(.horizontal,12)
   .frame(maxWidth:.infinity,minHeight:46,alignment:.leading)
   .background(Rectangle().fill(selected ? blue.opacity(configuration.isPressed ? 0.17:0.09):Color.primary.opacity(configuration.isPressed ? 0.11:hovered ? 0.055:0)))
   .overlay(alignment:.leading){Rectangle().fill(selected ? blue:Color.clear).frame(width:2,height:selected ? 26:0)}
   .contentShape(Rectangle())
   .onHover{hovered=$0}
   .animation(reduceMotion ? nil:.easeOut(duration:0.14),value:hovered)
   .animation(reduceMotion ? nil:.easeOut(duration:0.10),value:configuration.isPressed)
   .animation(reduceMotion ? nil:.easeInOut(duration:0.18),value:selected)
 }
}
struct MessageBubble:Shape{
 let outgoing:Bool
 let tail:Bool
 func path(in r:CGRect)->Path{
  let t:CGFloat=tail ? 7:0
  let x0=r.minX+(outgoing ? 0:t),x1=r.maxX-(outgoing ? t:0)
  let y0=r.minY,y1=r.maxY,k=min(17,(y1-y0)/2,(x1-x0)/2)
  var p=Path()
  p.move(to:CGPoint(x:x0+k,y:y0));p.addLine(to:CGPoint(x:x1-k,y:y0))
  p.addQuadCurve(to:CGPoint(x:x1,y:y0+k),control:CGPoint(x:x1,y:y0));p.addLine(to:CGPoint(x:x1,y:y1-k))
  if outgoing && tail{
   p.addQuadCurve(to:CGPoint(x:r.maxX,y:y1-1),control:CGPoint(x:x1,y:y1-2))
   p.addQuadCurve(to:CGPoint(x:x1-k,y:y1),control:CGPoint(x:x1-2,y:y1+1))
  }else{p.addQuadCurve(to:CGPoint(x:x1-k,y:y1),control:CGPoint(x:x1,y:y1))}
  p.addLine(to:CGPoint(x:x0+k,y:y1))
  if !outgoing && tail{
   p.addQuadCurve(to:CGPoint(x:r.minX,y:y1-1),control:CGPoint(x:x0+2,y:y1+1))
   p.addQuadCurve(to:CGPoint(x:x0,y:y1-k),control:CGPoint(x:x0,y:y1-2))
  }else{p.addQuadCurve(to:CGPoint(x:x0,y:y1-k),control:CGPoint(x:x0,y:y1))}
  p.addLine(to:CGPoint(x:x0,y:y0+k));p.addQuadCurve(to:CGPoint(x:x0+k,y:y0),control:CGPoint(x:x0,y:y0));p.closeSubpath();return p
 }
}
struct MessagesView:View{
 @ObservedObject var m:Store
 let dial:(String)->Void
 @AppStorage("smsNotificationPreviews") private var smsPreviews=false
 @State private var diagnostics=false
 @Environment(\.colorScheme) private var colorScheme
 @FocusState private var focus:Field?
 enum Field:Hashable{case recipient,composer,search}
 var peer:String{m.conversationKey(m.smsNumber)}
 var address:String{m.effectiveNumber}
 var conversation:[MessageRow]{Array(m.thread(peer).reversed())}
 var peers:[String]{m.peers.filter{n in m.searchText.isEmpty || n.localizedCaseInsensitiveContains(m.searchText) || PhonePresentation.display(n,mcc:m.homeMCC).localizedCaseInsensitiveContains(m.searchText) || n.contains(PhonePresentation.normalized(m.searchText)) && !PhonePresentation.normalized(m.searchText).isEmpty || m.thread(n).contains{$0.number.localizedCaseInsensitiveContains(m.searchText) || $0.body.localizedCaseInsensitiveContains(m.searchText)}}}
 var ready:Bool{m.telephonyReady && !m.busy && !m.rebooting}
 var canSend:Bool{ready && SMSCodec.encode(address,m.smsText) != nil && (m.smsMethod != "text" || SMSCodec.textCompatible(m.smsText))}
 func select(_ n:String){
  if n==peer && !n.isEmpty{focus = .composer;return}
  m.messageDrafts[peer]=m.smsText;m.selectedPeer=n;m.smsNumber=n.isEmpty ? "":PhonePresentation.display(m.replyAddress(n),mcc:m.homeMCC);m.smsText=m.messageDrafts[n] ?? ""
  focus=n.isEmpty ? .recipient:.composer
 }
 func send(){
  guard canSend else{return}
  let d=SendDraft(number:address,body:m.smsText,method:m.smsMethod)
  m.pending=Change(title:"发送短信",detail:d.number+"\n"+d.body+"\n可能产生短信费用。",commands:[],reload:false,draft:d)
 }
 var body:some View{
  HStack(spacing:0){
   sidebar.frame(width:234)
   Divider()
   VStack(spacing:0){
    header
    Divider()
    if !m.telephonyReady{HStack{Text(m.connected ? m.sim:"模块未连接").font(.system(size:12));Spacer();if m.connected && m.cfun != "1"{Action(title:"启用射频"){m.ask("启用射频","启用蜂窝网络。",["AT+CFUN=1"])}}}.padding(12).background(Color(nsColor:.controlBackgroundColor))}
    history
    composer
   }.frame(minWidth:350,maxWidth:.infinity,maxHeight:.infinity)
  }.background(Color(nsColor:.textBackgroundColor))

 }
 var sidebar:some View{
  VStack(spacing:0){
   HStack(spacing:10){
    HStack(spacing:6){Image(systemName:"magnifyingglass").foregroundStyle(.secondary);TextField("搜索",text:$m.searchText).textFieldStyle(.plain).focused($focus,equals:.search)}.padding(8).background(Color.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
    Button{select("")}label:{Image(systemName:"square.and.pencil").font(.system(size:19)).foregroundStyle(blue).frame(width:28,height:28).contentShape(Rectangle())}.buttonStyle(.plain).help("新短信")
   }.padding(12)
   Divider()
   ScrollView{LazyVStack(spacing:0){
    ForEach(peers,id:\.self){n in
     Button{select(n)}label:{
      VStack(alignment:.leading,spacing:5){
       HStack{if m.newSMS.contains(where:{m.conversationKey($0.row.number)==n}){Image(systemName:"circle.fill").font(.system(size:6)).foregroundStyle(blue)};Text(PhonePresentation.display(n,mcc:m.homeMCC)).font(.system(size:13,weight:.semibold)).lineLimit(1);Spacer(minLength:4);Text(shortDate(m.thread(n).first?.date ?? "")).font(.system(size:10)).foregroundStyle(.secondary)}
       Text(m.thread(n).first?.body ?? "").font(.system(size:12)).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading)
      }.padding(.vertical,5)
     }.buttonStyle(NavItemStyle(selected:peer==n))
     Divider().padding(.leading,14)
    }
    if peers.isEmpty{Text(m.smsLoaded ? "无短信":"尚未同步").font(.system(size:12)).foregroundStyle(.secondary).padding(24)}
   }}.frame(maxHeight:.infinity)
   Divider()
   HStack{Button{Task{await m.refreshInbox()}}label:{Image(systemName:"arrow.clockwise").frame(width:28,height:27)}.buttonStyle(.plain).disabled(!ready).help("同步短信");Spacer()
    Menu{Toggle("通知显示短信正文",isOn:$smsPreviews);Divider();Button("修复接收"){m.ask("修复短信接收","配置新短信存储及通知。",["AT+CNMI=2,1,0,0,0","AT+CPMS=\"ME\",\"ME\",\"ME\""])}.disabled(!ready);Button("清除本地发送记录"){m.pending=Change(title:"清除发送记录",detail:"仅删除本机发送记录。",commands:[],reload:false,localClear:"sent")}.disabled(m.sent.isEmpty)}label:{Image(systemName:"ellipsis").frame(width:26,height:27)}.menuStyle(.borderlessButton).fixedSize()
   }.padding(.horizontal,12).padding(.vertical,5)
  }.background(Color(nsColor:.windowBackgroundColor))
 }
 func shortDate(_ date:String)->String{
  return MessageIdentity.display(date)
 }
 func formatRecipient(){let formatted=PhonePresentation.display(m.smsNumber,mcc:m.homeMCC);if formatted != m.smsNumber{m.smsNumber=formatted}}
 var header:some View{
  HStack(spacing:10){
   Text("收件人：").foregroundStyle(.secondary)
   TextField("电话号码",text:$m.smsNumber).textFieldStyle(.plain).font(.system(size:14,weight:.medium)).focused($focus,equals:.recipient)
    .onSubmit{formatRecipient();focus = .composer}
    .onChange(of:focus){f in if f != .recipient{formatRecipient()}}
    .onAppear{if focus != .recipient{formatRecipient()}}
   if focus == .recipient && SMSCodec.validNumber(address) && PhonePresentation.display(m.smsNumber,mcc:m.homeMCC) != m.smsNumber{Text(PhonePresentation.display(m.smsNumber,mcc:m.homeMCC)).font(.system(size:11)).foregroundStyle(.secondary).lineLimit(1)}
   Spacer()
   Button{dial(address)}label:{Image(systemName:"phone").font(.system(size:15)).frame(width:32,height:30).contentShape(Rectangle())}.buttonStyle(.plain).foregroundStyle(blue).disabled(!SMSCodec.validNumber(address)).help("通话")
  }.padding(.horizontal,18).padding(.vertical,12).background(Color(nsColor:.controlBackgroundColor))
 }
 var history:some View{
  ScrollViewReader{proxy in
   ScrollView{LazyVStack(spacing:4){
    ForEach(Array(conversation.enumerated()),id:\.element.id){i,item in
     if i==0 || MessageIdentity.display(item.date,day:true) != MessageIdentity.display(conversation[i-1].date,day:true){Text(MessageIdentity.display(item.date,day:true)).font(.system(size:11,weight:.medium)).foregroundStyle(.secondary).padding(.vertical,12)}
     bubble(item,tail:i==conversation.count-1 || conversation[i+1].outgoing != item.outgoing)
    }
    if conversation.isEmpty{Text(peer.isEmpty ? "新短信":"无历史消息").font(.system(size:12)).foregroundStyle(.secondary).padding(.top,36)}
    Color.clear.frame(height:8).id("bottom")
   }.padding(.horizontal,18).padding(.vertical,12)}
   .onAppear{proxy.scrollTo("bottom",anchor:.bottom)}
   .onChange(of:peer){_ in proxy.scrollTo("bottom",anchor:.bottom)}
   .onChange(of:conversation.last?.id){_ in proxy.scrollTo("bottom",anchor:.bottom)}
  }.frame(maxWidth:.infinity,maxHeight:.infinity)
 }
 func bubble(_ item:MessageRow,tail:Bool)->some View{
  HStack(alignment:.bottom){
   if item.outgoing{Spacer(minLength:42)}
   VStack(alignment:item.outgoing ? .trailing:.leading,spacing:3){
    Text(PhonePresentation.links(item.body,outgoing:item.outgoing,dark:colorScheme == .dark)).font(.system(size:14)).textSelection(.enabled)
     .environment(\.openURL,OpenURLAction{url in
      guard url.scheme=="wwan-phone" else{return .discarded}
      let number=String(url.absoluteString.dropFirst("wwan-phone:".count))
      guard SMSCodec.validNumber(number) else{return .discarded}
      dial(number);return .handled
     })
     .foregroundStyle(item.outgoing ? Color.white:Color.primary)
     .padding(.horizontal,15).padding(.vertical,9)
     .background(MessageBubble(outgoing:item.outgoing,tail:tail).fill(item.outgoing ? blue : (colorScheme == .dark ? Color(red:0.23,green:0.23,blue:0.25):Color(red:0.90,green:0.90,blue:0.92))))
     .contextMenu{
      Button("复制"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(item.body,forType:.string)}
      if let idx=item.index{Button("删除",role:.destructive){m.pending=Change(title:"删除短信",detail:"永久删除此短信。",commands:["AT+CMGD=\(idx)"],reload:false,smsStorage:item.storage)}.disabled(!ready)}
     }
    if tail{Text(shortDate(item.date)+(item.outgoing ? " · "+item.state:"")).font(.system(size:10)).foregroundStyle(.secondary).padding(.horizontal,8).padding(.bottom,6)}
   }.frame(maxWidth:420,alignment:item.outgoing ? .trailing:.leading)
   if !item.outgoing{Spacer(minLength:42)}
  }
 }
 var composer:some View{
  VStack(alignment:.leading,spacing:7){
   if let draft=m.notificationDraft{HStack{Text("通知回复 · "+PhonePresentation.display(draft.number)).font(.system(size:11));Spacer();Button("查看并发送"){guard m.pending==nil else{return};m.pending=Change(title:"发送短信",detail:draft.number+"\n"+draft.body,commands:[],reload:false,draft:draft)}.disabled(!ready || m.pending != nil);Button("取消"){m.notificationDraft=nil}.buttonStyle(.borderless)}}
   if !m.smsResult.isEmpty{HStack{Text(m.smsResult).font(.system(size:11)).foregroundStyle(.secondary);Spacer();if !m.smsDiagnostic.isEmpty{Button("详情"){diagnostics.toggle()}.buttonStyle(.plain).foregroundStyle(blue).popover(isPresented:$diagnostics){ScrollView{Text(m.smsDiagnostic).font(.system(size:11,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}.padding(16).frame(width:400,height:260)}}}}
   HStack(alignment:.bottom,spacing:10){
    ZStack(alignment:.topLeading){
     if m.smsText.isEmpty{Text("短信").foregroundStyle(.tertiary).padding(.leading,5).padding(.top,8)}
     TextEditor(text:$m.smsText).font(.system(size:14)).scrollContentBackground(.hidden).focused($focus,equals:.composer).frame(height:48)
    }.padding(5).background(RoundedRectangle(cornerRadius:16).stroke(Color(nsColor:.separatorColor),lineWidth:0.8))
    Button{send()}label:{Image(systemName:"arrow.up").font(.system(size:17,weight:.semibold)).foregroundStyle(.white).frame(width:34,height:34).background(canSend ? blue:Color.gray.opacity(0.45),in:Circle())}.buttonStyle(.plain).disabled(!canSend).keyboardShortcut(.return,modifiers:.command).help("发送 · ⌘↵")
   }
   HStack{Menu{Button("标准 PDU"){m.smsMethod="auto"};Button("兼容文本"){m.smsMethod="text"}}label:{Text(m.smsMethod=="text" ? "兼容文本":"SMS").font(.system(size:11))}.menuStyle(.borderlessButton).fixedSize();Spacer();Text("\(m.smsText.utf16.count) 字符单元 · \(SMSCodec.encode(address,m.smsText)?.count ?? 0) 条").font(.system(size:10)).foregroundStyle(.secondary)}
  }.padding(14).background(Color(nsColor:.textBackgroundColor))
 }
}
extension Root {
 var statusBar:some View{
  HStack(spacing:9){
   statusItem("cable.connector",m.rebooting ? "重启中":m.connected ? "USB 已连接":"USB 未连接")
   Divider().frame(height:12)
   Text(m.activeName).lineLimit(1)
   Divider().frame(height:12)
   statusItem("antenna.radiowaves.left.and.right",m.radioName=="—" ? m.registrationLabel:m.radioName)
   if m.signalDisplay != "—"{Text(m.signalDisplay).monospacedDigit().lineLimit(1)}
   Divider().frame(height:12)
   statusItem("simcard",m.sim=="就绪" ? "SIM 就绪":m.cfun=="0" || m.cfun=="4" ? "射频关闭":"SIM 未就绪")
   if m.modeNeedsRestart{Text("待重启").foregroundStyle(blue).lineLimit(1)}
   Spacer(minLength:2)
   if m.busy{Text("处理中").lineLimit(1)}else if let d=m.updated{Text(d,style:.time).monospacedDigit().lineLimit(1).help(m.status.isEmpty ? "最近刷新":m.status)}
   Text("0.6.6").monospacedDigit()
  }.font(.system(size:10)).foregroundStyle(.secondary).padding(.horizontal,12).frame(height:27).background(Color(nsColor:.windowBackgroundColor))
 }
 func statusItem(_ icon:String,_ label:String)->some View{HStack(spacing:4){Image(systemName:icon);Text(label).lineLimit(1)}}
}
