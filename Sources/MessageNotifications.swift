import Foundation
import SwiftUI
import AppKit
import UserNotifications

struct MessageFingerprint:Hashable{
 let storage:String
 let id:String
 let number:String
 let body:String
 let date:String
 init(_ row:MessageRow){storage=row.storage;id=row.id;number=row.number;body=row.body;date=row.date}
}
struct MessageArrival:Identifiable,Equatable{
 let id=UUID()
 let sim:String
 let row:MessageRow
}
struct InboxTracker{
 private var sim=""
 private var snapshots:[String:Set<MessageFingerprint>]=[:]
 mutating func reset(_ key:String){sim=key;snapshots=[:]}
 mutating func ingest(_ rows:[MessageRow],storages:Set<String>,sim key:String)->[MessageArrival]{
  guard !key.isEmpty else{reset("");return []}
  if sim != key{reset(key)}
  var result:[MessageArrival]=[]
  for storage in storages.sorted(){
   let received=rows.filter{$0.storage==storage && !$0.outgoing}
   let current=Set(received.map(MessageFingerprint.init))
   if let previous=snapshots[storage]{
    result += received.filter{!previous.contains(MessageFingerprint($0))}.map{MessageArrival(sim:key,row:$0)}
   }
   snapshots[storage]=current
  }
  return result.sorted{$0.row.date<$1.row.date}
 }
}
extension Store{
 func acceptInbox(_ rows:[MessageRow],storages:Set<String>){
  let events=inboxTracker.ingest(rows,storages:storages,sim:simKey)
  inbox=inbox.filter{!storages.contains($0.storage)}+rows
  smsLoaded=true
  if !events.isEmpty{newSMS += events}
 }
 func resetMessageAlerts(){
  inboxTracker.reset(simKey);newSMS=[];messageDrafts=[:];smsNumber="";smsText="";notificationDraft=nil
 }
 func openConversation(_ number:String){
  let key=conversationKey(number),old=conversationKey(smsNumber)
  if old != key{
   messageDrafts[old]=smsText
   smsNumber=PhonePresentation.display(replyAddress(key),mcc:homeMCC)
   smsText=messageDrafts[key] ?? ""
  }
  selectedPeer=key
 }
}
extension CallNotifications{
 func postSMS(_ event:MessageArrival,allowPreview:Bool)async{
  if !configured{await configure()}
  guard smsEvents[event.id.uuidString]==nil else{return}
  let id="cellular.sms."+event.id.uuidString
  smsEvents[event.id.uuidString]=event
  let center=UNUserNotificationCenter.current()
  let settings=await center.notificationSettings()
  authorized=settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
  guard authorized,smsEvents[event.id.uuidString] != nil else{return}
  let content=UNMutableNotificationContent()
  content.title=PhonePresentation.display(event.row.number)
  content.subtitle="短信"
  content.body=allowPreview ? String(event.row.body.prefix(160)):"收到一条新短信"
  content.sound = .default
  content.categoryIdentifier=SMSCodec.validNumber(SMSCodec.normalized(event.row.number)) ? "CELLULAR_SMS":"CELLULAR_SMS_VIEW"
  content.threadIdentifier="cellular.sms"
  do{try await center.add(UNNotificationRequest(identifier:id,content:content,trigger:nil))}
  catch{notificationError=error.localizedDescription}
  if smsEvents[event.id.uuidString]==nil{center.removeDeliveredNotifications(withIdentifiers:[id]);center.removePendingNotificationRequests(withIdentifiers:[id])}
 }
 func clearSMS(_ events:[MessageArrival]){
  let center=UNUserNotificationCenter.current()
  let ids=events.map{"cellular.sms."+$0.id.uuidString}
  for e in events{smsEvents.removeValue(forKey:e.id.uuidString)}
  center.removeDeliveredNotifications(withIdentifiers:ids)
  center.removePendingNotificationRequests(withIdentifiers:ids)
 }
}
extension Root{
 var smsBubble:some View{
  Group{
   if m.incomingCall==nil,let event=m.newSMS.last,page != 4 || m.conversationKey(m.smsNumber) != m.conversationKey(event.row.number){
    HStack(spacing:12){
     Image(systemName:"message.fill").font(.system(size:20)).foregroundStyle(blue).frame(width:32)
     VStack(alignment:.leading,spacing:3){
      Text(PhonePresentation.display(event.row.number,mcc:m.homeMCC)).font(.system(size:13,weight:.semibold)).lineLimit(1)
      Text(smsPreviews ? event.row.body:"新短信").font(.system(size:12)).foregroundStyle(.secondary).lineLimit(1)
     }
     Spacer()
     Button("查看"){openSMS(event)}.buttonStyle(.bordered)
     Button{dismissSMS([event])}label:{Image(systemName:"xmark").font(.system(size:11,weight:.medium)).frame(width:22,height:22)}.buttonStyle(.borderless).help("关闭")
    }.padding(.horizontal,16).padding(.vertical,10)
     .background(RoundedRectangle(cornerRadius:10).fill(Color(nsColor:.controlBackgroundColor)))
     .padding(.horizontal,20).padding(.vertical,6)
   }
  }
 }
 func dismissSMS(_ events:[MessageArrival]){
  let ids=Set(events.map(\.id))
  m.newSMS.removeAll{ids.contains($0.id)}
  notifications.clearSMS(events)
 }
 func openSMS(_ event:MessageArrival){
  guard m.simKey==event.sim else{return}
  m.openConversation(event.row.number);page=4
  let peer=m.conversationKey(event.row.number)
  dismissSMS(m.newSMS.filter{m.conversationKey($0.row.number)==peer})
 }
 @MainActor func respondToSMS(_ action:String,event:MessageArrival,text:String?)async{
  guard m.simKey==event.sim,m.telephonyReady else{return}
  guard action=="OPEN_SMS" || action==UNNotificationDefaultActionIdentifier || action=="REPLY_SMS" else{return}
  openSMS(event)
  if action=="REPLY_SMS",let text=text,!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
   let number=SMSCodec.normalized(m.replyAddress(m.conversationKey(event.row.number)))
   guard SMSCodec.encode(number,text) != nil else{m.smsResult="回复内容或号码无效";return}
   // A notification reply never silently replaces an existing draft.
   m.notificationDraft=SendDraft(number:number,body:text,method:"auto")
   m.smsResult="通知回复待发送"
  }
 }
 func clearVisibleSMS(){
  guard page==4,NSApplication.shared.isActive else{return}
  let key=m.conversationKey(m.smsNumber)
  let visible=m.newSMS.filter{m.conversationKey($0.row.number)==key}
  if !visible.isEmpty{dismissSMS(visible)}
 }
 func dispatchSMSAlerts()async{
  let events=m.newSMS
  for e in events{
   guard m.simKey==e.sim,m.newSMS.contains(e) else{continue}
   if page==4,NSApplication.shared.isActive,m.conversationKey(m.smsNumber)==m.conversationKey(e.row.number){
    dismissSMS([e])
   }else{await notifications.postSMS(e,allowPreview:smsPreviews)}
  }
 }
}
