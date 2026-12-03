import SwiftUI
import AppKit
import UserNotifications

struct IncomingCall:Equatable,Sendable{
 let index:String
 let number:String
 let waiting:Bool
 static func read(_ response:String)->IncomingCall?{
  guard ok(response) else{return nil}
  for line in lines(response) where line.hasPrefix("+CLCC:"){
   let a=fields(String(line.dropFirst(6)))
   guard a.count>=5,a[1]=="1",["4","5"].contains(a[2]),a[3]=="0" else{continue}
   return IncomingCall(index:a[0],number:a.count>5 ? a[5]:"",waiting:a[2]=="5")
  }
  return nil
 }
 var display:String{number.isEmpty ? "未知号码":PhonePresentation.display(number)}
 func matches(_ other:IncomingCall)->Bool{
  index==other.index && waiting==other.waiting && (number.isEmpty || number==other.number)
 }
}
extension Store{
 var incomingCall:IncomingCall?{
  guard connected,!rebooting else{return nil}
  return IncomingCall.read(raw["AT+CLCC"] ?? "")
 }
 func answerIncoming(_ expected:IncomingCall,accept:Bool)async->Bool{
  // Never execute an old notification against an unrelated call.
  guard connected,!rebooting,!expected.waiting,!busy else{callResult="来电操作暂不可用";return false}
  for _ in 0..<30{
   if !polling{break}
   try? await Task.sleep(nanoseconds:50_000_000)
   if Task.isCancelled{return false}
  }
  guard connected,!busy,!polling,!rebooting else{callResult="模块正在处理其他指令";return false}
  busy=true
  let r=await Task.detached{Transport.run(["AT+CLCC"])}.value
  if let s=r.values["AT+CLCC"]{raw["AT+CLCC"]=s;trackCalls()}
  guard r.error.isEmpty,let live=incomingCall,expected.matches(live),
        calls.count==1 else{busy=false;callResult="来电已结束或状态已改变";return false}
  // Prepare USB voice only when answering, and never initiate a new outgoing call.
  if accept{
   let c="AT+QPCMV=1,2"
   let u=await Task.detached{Transport.run([c])}.value
   if !ok(u.values[c] ?? ""){callDiagnostic="UAC 启用失败："+(u.values[c] ?? u.error)}
   let check=await Task.detached{Transport.run(["AT+CLCC"])}.value
   if let s=check.values["AT+CLCC"]{raw["AT+CLCC"]=s;trackCalls()}
   guard check.error.isEmpty,let current=incomingCall,expected.matches(current),calls.count==1 else{busy=false;callResult="来电已结束或状态已改变";return false}
  }
  let c=accept ? "ATA":"ATH"
  let result=await Task.detached{Transport.run([c])}.value
  let accepted=result.error.isEmpty && ok(result.values[c] ?? "")
  busy=false
  callResult=accepted ? (accept ? "接听指令已接受":"已拒接"):"来电操作失败"
  if !accepted{callDiagnostic=result.error+" "+(result.values[c] ?? "")}
  await pollCalls()
  return accepted
 }
}
@MainActor final class CallNotifications:NSObject,ObservableObject,UNUserNotificationCenterDelegate{
 @Published var authorized=false
 @Published var notificationError=""
 var configured=false
 var smsEvents:[String:MessageArrival]=[:]
 var onSMS:((String,MessageArrival,String?) async ->Void)?
 private var active:IncomingCall?
 private var token:String?
 private var posted=false
 var onAction:((String,IncomingCall) async ->Void)?
 private let category="CELLULAR_INCOMING"
 private let waitingCategory="CELLULAR_WAITING"
 private let prefix="cellular.incoming."
 func configure()async{
  let center=UNUserNotificationCenter.current()
  center.delegate=self
  if !configured{
   configured=true
   let accept=UNNotificationAction(identifier:"ACCEPT_CALL",title:"接听",options:[.foreground,.authenticationRequired])
   let reject=UNNotificationAction(identifier:"REJECT_CALL",title:"拒接",options:[.destructive,.authenticationRequired])
   let openSMS=UNNotificationAction(identifier:"OPEN_SMS",title:"查看",options:[.foreground,.authenticationRequired])
   let replySMS=UNTextInputNotificationAction(identifier:"REPLY_SMS",title:"回复",options:[.foreground,.authenticationRequired],textInputButtonTitle:"继续",textInputPlaceholder:"短信")
   center.setNotificationCategories([
    UNNotificationCategory(identifier:"CELLULAR_SMS",actions:[replySMS,openSMS],intentIdentifiers:[],options:[]),
    UNNotificationCategory(identifier:"CELLULAR_SMS_VIEW",actions:[openSMS],intentIdentifiers:[],options:[]),
    UNNotificationCategory(identifier:category,actions:[accept,reject],intentIdentifiers:[],options:[]),
    UNNotificationCategory(identifier:waitingCategory,actions:[],intentIdentifiers:[],options:[])
   ])
   let pending=await center.pendingNotificationRequests()
   let delivered=await center.deliveredNotifications()
   let ids=pending.map(\.identifier)+delivered.map{$0.request.identifier}
   let old=ids.filter{$0.hasPrefix(prefix) || $0.hasPrefix("cellular.sms.")}
   center.removePendingNotificationRequests(withIdentifiers:old)
   center.removeDeliveredNotifications(withIdentifiers:old)
   let settings=await center.notificationSettings()
   if settings.authorizationStatus == .notDetermined{
    do{_ = try await center.requestAuthorization(options:[.alert,.sound])}
    catch{notificationError=error.localizedDescription}
   }
  }
  let settings=await center.notificationSettings()
  authorized=settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
 }
 func update(_ call:IncomingCall?)async{
  let center=UNUserNotificationCenter.current()
  if let old=active,let call=call,old.matches(call){
   active=call
   if posted{return}
  }else{
   if let id=token{center.removePendingNotificationRequests(withIdentifiers:[id]);center.removeDeliveredNotifications(withIdentifiers:[id])}
   token=nil;active=call;posted=false
  }
  guard let call=call else{return}
  if !configured{await configure()}
  guard active==call,!posted else{return}
  let settings=await center.notificationSettings()
  authorized=settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
  guard authorized,active==call,!posted else{return}
  let id=prefix+UUID().uuidString
  token=id;posted=true
  let content=UNMutableNotificationContent()
  content.title=call.waiting ? "等待来电":"蜂窝来电"
  // Number remains in macOS local notifications, with previews governed by system settings.
  content.body=call.display
  content.categoryIdentifier=call.waiting ? waitingCategory:category
  content.sound = .default
  do{try await center.add(UNNotificationRequest(identifier:id,content:content,trigger:nil))}
  catch{notificationError=error.localizedDescription;posted=false}
  if token != id{
   center.removePendingNotificationRequests(withIdentifiers:[id])
   center.removeDeliveredNotifications(withIdentifiers:[id])
  }
 }
 nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping(UNNotificationPresentationOptions)->Void){
  completionHandler([.banner,.list,.sound])
 }
 nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,withCompletionHandler completionHandler:@escaping()->Void){
  let id=response.notification.request.identifier
  let action=response.actionIdentifier
  let text=(response as? UNTextInputNotificationResponse)?.userText
  Task{@MainActor in
   defer{completionHandler()}
   if id.hasPrefix("cellular.sms."),let event=smsEvents[String(id.dropFirst("cellular.sms.".count))]{
    await onSMS?(action,event,text);return
   }
   guard id==token,let call=active else{return}
   await onAction?(action,call)
  }
 }
 func testNotification()async{
  await configure()
  guard authorized else{notificationError="请在系统设置中允许 Cellular 通知";return}
  let content=UNMutableNotificationContent()
  content.title="ASTROLAB Cellular"
  content.body="来电通知测试"
  content.sound = .default
  do{try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"cellular.notification.test",content:content,trigger:nil));notificationError=""}
  catch{notificationError=error.localizedDescription}
 }
 func invalidate(){
  let center=UNUserNotificationCenter.current()
  if let id=token{center.removePendingNotificationRequests(withIdentifiers:[id]);center.removeDeliveredNotifications(withIdentifiers:[id])}
  token=nil;active=nil;posted=false
 }
}
struct IncomingCallBubble:View{
 let call:IncomingCall
 let disabled:Bool
 let answer:()->Void
 let reject:()->Void
 let viewCall:()->Void
 var body:some View{
  HStack(spacing:12){
   Image(systemName:"phone.arrow.down.left").font(.system(size:20,weight:.medium)).foregroundStyle(blue).frame(width:32)
   VStack(alignment:.leading,spacing:3){
    Text(call.waiting ? "等待来电":"来电").font(.system(size:11)).foregroundStyle(.secondary)
    Text(call.display).font(.system(size:15,weight:.semibold)).lineLimit(1).textSelection(.enabled)
   }
   Spacer(minLength:16)
   if call.waiting{Button("查看",action:viewCall).buttonStyle(.bordered)}
   else{
    Button(action:reject){Label("拒接",systemImage:"phone.down.fill")}.buttonStyle(.bordered).foregroundStyle(.red).disabled(disabled)
    Button(action:answer){Label("接听",systemImage:"phone.fill")}.buttonStyle(.borderedProminent).tint(.green).disabled(disabled)
   }
  }
  .padding(.horizontal,16).padding(.vertical,10)
  .background(RoundedRectangle(cornerRadius:11).fill(Color(nsColor:.controlBackgroundColor)))
  .overlay(RoundedRectangle(cornerRadius:11).stroke(Color(nsColor:.separatorColor).opacity(0.5),lineWidth:0.5))
  .accessibilityElement(children:.contain)
 }
}
extension Root{
 @MainActor func respondToIncoming(_ call:IncomingCall,accept:Bool)async{
  if accept{page=5}
  if await m.answerIncoming(call,accept:accept){
   if accept{await autoCallAudio()}
  }
  await notifications.update(m.incomingCall)
 }
 var incomingBubble:some View{
  Group{
   if let call=m.incomingCall{
    IncomingCallBubble(call:call,disabled:m.busy || m.rebooting,answer:{Task{await respondToIncoming(call,accept:true)}},reject:{Task{await respondToIncoming(call,accept:false)}},viewCall:{page=5})
     .padding(.horizontal,20).padding(.vertical,8)
     .transition(.opacity.combined(with:.move(edge:.top)))
   }
  }.animation(.easeInOut(duration:0.18),value:m.incomingCall != nil)
 }
}
