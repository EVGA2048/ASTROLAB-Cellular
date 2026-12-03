import SwiftUI
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

struct IMEIBarcode: View {
 let number: String
 var image: CGImage? {
  let f = CIFilter.code128BarcodeGenerator()
  f.message = Data(number.utf8); f.quietSpace = 12; f.barcodeHeight = 48
  guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 4, y: 4)) else { return nil }
  return CIContext().createCGImage(out, from: out.extent)
 }
 var body: some View {
  VStack(alignment:.leading,spacing:8){
   if let img=image {
    VStack(spacing:7){Image(decorative:img,scale:2).resizable().interpolation(.none).scaledToFit().frame(maxWidth:420).accessibilityLabel("IMEI Code 128"); Text(number).font(.system(size:13,design:.monospaced)).tracking(2).foregroundStyle(Color.black)}
      .padding(12).background(Color.white).overlay(Rectangle().stroke(Color.gray.opacity(0.4),lineWidth:0.5))
    HStack {
     Action(title:"复制 IMEI"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(number,forType:.string)}
     Action(title:"导出 PNG"){let panel=NSSavePanel();panel.nameFieldStringValue="IMEI-Code128.png";panel.allowedContentTypes=[.png];if panel.runModal() == .OK,let url=panel.url,let data=NSBitmapImageRep(cgImage:img).representation(using:.png,properties:[:]){do{try data.write(to:url,options:.atomic)}catch{NSAlert(error:error).runModal()}}}
    }
   }
  }
 }
}

enum SMSCodec {
 static func validNumber(_ n:String)->Bool {
  let d=n.hasPrefix("+") ? String(n.dropFirst()):n
  return (1...15).contains(d.count) && d.allSatisfy{$0.isASCII && $0.isNumber}
 }
 static func submit(_ n:String,_ text:String)->(String,Int)? {
  guard validNumber(n), !text.isEmpty, text.utf16.count<=70 else{return nil}
  let d=n.hasPrefix("+") ? String(n.dropFirst()):n
  var chars=Array(d);if chars.count%2 != 0{chars.append("F")}
  var addr="";for i in stride(from:0,to:chars.count,by:2){addr += String(chars[i+1])+String(chars[i])}
  let body=text.utf16.map{String(format:"%04X",Int($0))}.joined()
  let pdu="000100"+String(format:"%02X",d.count)+(n.hasPrefix("+") ? "91":"81")+addr+"0008"+String(format:"%02X",text.utf16.count*2)+body
  return (pdu,pdu.count/2-1)
 }
 static let alphabet=Array("@£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞ\u{1B}ÆæßÉ !\"#¤%&'()*+,-./0123456789:;<=>?¡ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÑÜ§¿abcdefghijklmnopqrstuvwxyzäöñüà")
 static let extensionTable:[Int:Character]=[10:"\u{000C}",20:"^",40:"{",41:"}",47:"\\",60:"[",61:"~",62:"]",64:"|",101:"€"]
 static func seven(_ b:[UInt8],count:Int,offset:Int=0)->String {
  var s="",esc=false
  for i in 0..<max(0,count){let bit=offset+i*7;let idx=bit/8;guard idx<b.count else{break};let word=Int(b[idx]) | (idx+1<b.count ? Int(b[idx+1])<<8:0);let v=(word>>(bit%8))&127
   if esc{s.append(extensionTable[v] ?? "�");esc=false}else if v==27{esc=true}else if v<alphabet.count{s.append(alphabet[v])}
  };return s
 }
 static func decode(_ hex:String)->(String,String,String)?{
  let h=Array(hex);guard h.count%2==0,h.count>=4 else{return nil}
  var b:[UInt8]=[];for i in stride(from:0,to:h.count,by:2){guard let v=UInt8(String(h[i...i+1]),radix:16)else{return nil};b.append(v)}
  var p=Int(b[0])+1;guard p<b.count else{return nil};let first=b[p];p+=1
  let kind=first&3;guard kind==0 || kind==1 else{return nil}
  if kind==1{p+=1}
  guard p+1<b.count else{return nil};let n=Int(b[p]),toa=b[p+1];p+=2
  let alnum=(toa&0x70)==0x50;let size=(n+1)/2
  guard p+size<=b.count else{return nil}
  let a=Array(b[p..<p+size]);p+=size
  var number=""
  if alnum{number=seven(a,count:n*4/7)}else{
   for x in a{number+=String(format:"%X%X",x&15,x>>4)}
   number=String(number.prefix(n));if (toa&0x70)==0x10{number="+"+number}
  }
  guard p+1<b.count else{return nil};let dcs=b[p+1];p+=2
  var date=""
  if kind==0{guard p+7<b.count else{return nil};date=MessageIdentity.timestamp(Array(b[p..<p+7]));p+=7}
  else{let vpf=(first>>3)&3;p += vpf==0 ? 0:vpf==2 ? 1:7}
  guard p<b.count else{return nil};let udl=Int(b[p]);p+=1;let payload=Array(b[p...])
  let header=(first&0x40) != 0 && !payload.isEmpty ? Int(payload[0])+1:0
  guard header<=payload.count else{return nil}
  let msg:String
  if (dcs&0x0C)==8{let a=Array(payload.prefix(udl).dropFirst(header));var words:[UInt16]=[];for i in stride(from:0,to:max(0,a.count-1),by:2){words.append(UInt16(a[i])<<8|UInt16(a[i+1]))};msg=String(decoding:words,as:UTF16.self)}
  else if (dcs&0x0C)==0{let hs=(header*8+6)/7;msg=seven(payload,count:udl-hs,offset:hs*7)}
  else{msg="[二进制短信] "+hex}
  return(number,date,(header>0 ? "[分段/扩展短信] ":"")+msg)
 }
}
struct SMSItem:Identifiable {
 let id:Int;let state:String;let number:String;let date:String;let body:String
 static func parse(_ raw:String)->[SMSItem]{
  let a=lines(raw);var out:[SMSItem]=[]
  for i in a.indices where a[i].hasPrefix("+CMGL:"){
   let f=fields(String(a[i].dropFirst(6)));guard f.count>=2,let idx=Int(f[0]),i+1<a.count else{continue}
   let pdu=a[i+1],decoded=SMSCodec.decode(pdu)
   out.append(SMSItem(id:idx,state:["0":"未读","1":"已读","2":"未发送","3":"已发送"][f[1]] ?? f[1],number:decoded?.0 ?? "—",date:decoded?.1 ?? "",body:decoded?.2 ?? "无法解码 · "+pdu))
  };return out
 }
}

struct MessageRow:Identifiable,Codable,Equatable {
 let id:String
 let number:String
 let body:String
 let date:String
 let outgoing:Bool
 let state:String
 let storage:String
 let index:Int?
}
struct CallRecord:Identifiable,Codable {
 let id:UUID
 let number:String
 let date:Date
 let kind:String
}
extension SMSCodec {
 static func normalized(_ text:String)->String {PhonePresentation.normalized(text)}
 static func encode(_ n:String,_ text:String,ref:Int=42)->[(String,Int)]?{
  guard validNumber(n),!text.isEmpty,text.utf16.count<=670 else{return nil}
  if text.utf16.count<=70,let x=submit(n,text){return [x]}
  var chunks=[String](),part=""
  for c in text{if (part+String(c)).utf16.count>67{if part.isEmpty{return nil};chunks.append(part);part=""};part.append(c)}
  if !part.isEmpty{chunks.append(part)}
  guard chunks.count<=10 else{return nil}
  let d=n.hasPrefix("+") ? String(n.dropFirst()):n
  var chars=Array(d);if chars.count%2 != 0{chars.append("F")}
  var addr="";for i in stride(from:0,to:chars.count,by:2){addr += String(chars[i+1])+String(chars[i])}
  return chunks.enumerated().map{i,c in
   let body=c.utf16.map{String(format:"%04X",Int($0))}.joined()
   let header=String(format:"050003%02X%02X%02X",ref,chunks.count,i+1)
   let p="004100"+String(format:"%02X",d.count)+(n.hasPrefix("+") ? "91":"81")+addr+"0008"+String(format:"%02X",c.utf16.count*2+6)+header+body
   return(p,p.count/2-1)
  }
 }
 static func textCompatible(_ s:String)->Bool{!s.isEmpty && s.count<=160 && s.unicodeScalars.allSatisfy{(32...126).contains(Int($0.value)) && !"[]{}\\^~|`".unicodeScalars.contains($0)}}
}
extension Store {
 var telephonyReady:Bool{connected && cfun=="1" && sim=="就绪"}
 var calls:[[String]]{lines(raw["AT+CLCC"] ?? "").filter{$0.hasPrefix("+CLCC:")}.map{fields(String($0.dropFirst(6)))}}
 var incoming:Bool{calls.contains{$0.count>2 && ["4","5"].contains($0[2])}}
 var allMessages:[MessageRow]{(inbox+sent).sorted{$0.date>$1.date}}
 var peers:[String]{var used=Set<String>();return allMessages.map{conversationKey($0.number)}.filter{used.insert($0).inserted}}
 var effectiveNumber:String{SMSCodec.normalized(smsNumber)}
 var effectiveCall:String{SMSCodec.normalized(callNumber)}
 var isoNow:String{ISO8601DateFormatter().string(from:Date()).replacingOccurrences(of:"T",with:" ").replacingOccurrences(of:"Z",with:" UTC")}
 func syncSIM(){
  let id=(clean(raw["AT+QCCID"] ?? "").first ?? "").filter(\.isNumber)
  guard id.count>=15 else{if !simKey.isEmpty{simKey="";resetMessageAlerts();sent=[];callHistory=[];inbox=[];selectedPeer="";smsLoaded=false};return};if simKey==id{return}
  simKey=id;resetMessageAlerts();inbox=[];smsLoaded=false;lastInboxPoll = .distantPast;selectedPeer="";lastCallSignature=""
  sent=(try? JSONDecoder().decode([MessageRow].self,from:UserDefaults.standard.data(forKey:"sent."+id) ?? Data())) ?? []
  callHistory=(try? JSONDecoder().decode([CallRecord].self,from:UserDefaults.standard.data(forKey:"calls."+id) ?? Data())) ?? []
 }
 func persistHistory(){guard !simKey.isEmpty else{return}
  if let d=try? JSONEncoder().encode(Array(sent.prefix(500))){UserDefaults.standard.set(d,forKey:"sent."+simKey)}
  if let d=try? JSONEncoder().encode(Array(callHistory.prefix(100))){UserDefaults.standard.set(d,forKey:"calls."+simKey)}
 }
 func trackCalls(){
  guard ok(raw["AT+CLCC"] ?? "") else{return}
  if calls.isEmpty{lastCallSignature="";return}
  let c=calls[0];guard c.count>=3 else{return}
  let number=c.count>5 ? c[5]:"未知号码";let sig=c[0]+":"+c[1]+":"+number
  if sig != lastCallSignature{lastCallSignature=sig;callHistory.insert(CallRecord(id:UUID(),number:number,date:Date(),kind:c[1]=="1" ? "来电":"去电"),at:0);persistHistory()}
 }
 func pollCalls()async{
  guard connected,!busy,!polling else{return};polling=true
  let r=await Task.detached{Transport.run(["AT+CLCC"])}.value
  if let s=r.values["AT+CLCC"]{raw["AT+CLCC"]=s;trackCalls()}
  polling=false
 }
 func refreshInbox(quiet:Bool=false)async{
  guard !busy,!polling,telephonyReady else{return}
  if !quiet{busy=true}else{polling=true};lastInboxPoll=Date()
  let result=await Task.detached{()->([MessageRow],String,Set<String>) in
   var out:[MessageRow]=[],errs:[String]=[];var successful=Set<String>()
   let mode=Transport.run(["AT+CMGF=0"])
   guard ok(mode.values["AT+CMGF=0"] ?? "") else{return([],mode.error+" "+(mode.values["AT+CMGF=0"] ?? ""),[])}
   let notify=Transport.run(["AT+CNMI?"]);if value(notify.values["AT+CNMI?"] ?? "","+CNMI:") != "2,1,0,0,0"{let fix=Transport.run(["AT+CNMI=2,1,0,0,0"]);if !ok(fix.values["AT+CNMI=2,1,0,0,0"] ?? ""){errs.append("短信通知配置失败")}}
   for loc in ["SM","ME"]{
    let sel="AT+CPMS=\""+loc+"\"";let selection=Transport.run([sel]);if !ok(selection.values[sel] ?? ""){errs.append(loc+": "+(selection.values[sel] ?? selection.error));continue};let r=Transport.run(["AT+CMGL=4"])
    if !ok(r.values["AT+CMGL=4"] ?? ""){errs.append(loc+": "+(r.error.isEmpty ? (r.values["AT+CMGL=4"] ?? r.values[sel] ?? "无响应"):r.error));continue}
    successful.insert(loc)
    out += SMSItem.parse(r.values["AT+CMGL=4"] ?? "").map{MessageRow(id:loc+":"+String($0.id),number:$0.number,body:$0.body,date:$0.date,outgoing:["已发送","未发送"].contains($0.state),state:$0.state,storage:loc,index:$0.id)}
   }
   return(out,errs.joined(separator:"\n"),successful)
  }.value
  busy=false;polling=false
  if !result.2.isEmpty{acceptInbox(result.0,storages:result.2);if selectedPeer.isEmpty && smsNumber.isEmpty && smsText.isEmpty,let p=peers.first{selectedPeer=p;smsNumber=replyAddress(p)}}
  if !result.1.isEmpty && !quiet{smsDiagnostic=result.1;smsResult = !result.2.isEmpty ? "部分存储读取失败":"短信同步失败"}
  else if !quiet{smsResult="短信已同步"}
 }
 func smsOperation(_ op:String,storage:String,payload:String?=nil)async{
  while polling{try? await Task.sleep(nanoseconds:50_000_000)}
  guard !busy,!polling,telephonyReady else{return}
  guard let idx=Int(op.replacingOccurrences(of:"AT+CMGD=",with:"")),let expected=inbox.first(where:{$0.storage==storage && $0.index==idx}) else{return}
  busy=true
  let r=await Task.detached{()->Reply in
   for c in ["AT+CMGF=0","AT+CPMS=\""+storage+"\""]{
    let q=Transport.run([c]);if !q.error.isEmpty || !ok(q.values[c] ?? ""){return Reply(error:q.error+" "+(q.values[c] ?? ""))}
   }
   let check=Transport.run(["AT+CMGL=4"])
   guard ok(check.values["AT+CMGL=4"] ?? ""),let item=SMSItem.parse(check.values["AT+CMGL=4"] ?? "").first(where:{$0.id==idx}),item.number==expected.number,item.body==expected.body,item.date==expected.date else{return Reply(error:"短信位置已变化，请刷新后重试。")}
   return Transport.run([op])
  }.value
  busy=false
  if r.error.isEmpty && ok(r.values[op] ?? ""){smsResult="已删除";await refreshInbox()}
  else{smsResult="操作失败";smsDiagnostic=r.error+" "+(r.values[op] ?? "")}
 }
 func sendMessage(number:String,body:String,method:String)async{
  while polling{try? await Task.sleep(nanoseconds:50_000_000)}
  guard !busy,!polling,telephonyReady else{return}
  let useText=method=="text";guard !useText || SMSCodec.textCompatible(body) else{return}
  guard let pdus=SMSCodec.encode(number,body,ref:Int.random(in:0...255)) else{return}
  busy=true;smsResult="正在发送…";smsDiagnostic=""
  let result=await Task.detached{()->(Int,Int,String) in
   var completed=0,diag=""
   func command(_ c:String)->Bool{let r=Transport.run([c]);let s=r.values[c] ?? "";if !ok(s){diag += c+"\n"+s+"\n"+r.error+"\n";return false};return true}
   if useText{
    let old=Transport.run(["AT+CSCS?","AT+CSMP?","AT+CMGF?"])
    let charset=value(old.values["AT+CSCS?"] ?? "","+CSCS:")
    let params=value(old.values["AT+CSMP?"] ?? "","+CSMP:")
    let format=value(old.values["AT+CMGF?"] ?? "","+CMGF:")
    guard !charset.isEmpty,!params.isEmpty,!format.isEmpty else{return(0,1,"无法读取原短信配置")}
    defer{_ = command("AT+CSMP="+params);_ = command("AT+CSCS="+charset);_ = command("AT+CMGF="+format)}
    guard command("AT+CMGF=1"),command("AT+CSCS=\"IRA\""),command("AT+CSMP=17,167,0,0") else{return(0,1,diag)}
    let cmd="AT+CMGS=\""+number+"\","+(number.hasPrefix("+") ? "145":"129")
    let r=Transport.run([cmd],payload:body,textMode:true);let s=r.values[cmd] ?? "";diag += cmd+"\n"+s+"\n"+r.error
    if ok(s)&&s.contains("+CMGS:"){completed=1};return(completed,1,diag)
   }
   guard command("AT+CMGF=0") else{return(0,pdus.count,diag)}
   for p in pdus{
    let cmd="AT+CMGS="+String(p.1);let r=Transport.run([cmd],payload:p.0);let s=r.values[cmd] ?? ""
    diag += cmd+"\n"+s+"\n"+r.error+"\n"
    guard ok(s),s.contains("+CMGS:") else{break};completed+=1
   };return(completed,pdus.count,diag)
  }.value
  busy=false;smsDiagnostic=result.2
  if result.0==result.1{if notificationDraft?.number==number && notificationDraft?.body==body{notificationDraft=nil};smsResult="已提交 · 尚未确认送达";sent.insert(MessageRow(id:UUID().uuidString,number:number,body:body,date:isoNow,outgoing:true,state:"已提交",storage:"LOCAL",index:nil),at:0);persistHistory();if smsText==body && effectiveNumber==number{smsText=""};selectedPeer=conversationKey(number)}
  else{if result.0>0 && notificationDraft?.number==number && notificationDraft?.body==body{notificationDraft=nil};smsResult=result.0>0 ? "部分提交 \(result.0)/\(result.1)，不要直接重发":"发送失败或结果未确认";if result.0>0{sent.insert(MessageRow(id:UUID().uuidString,number:number,body:body,date:isoNow,outgoing:true,state:"部分提交",storage:"LOCAL",index:nil),at:0);persistHistory()}}
 }
}
extension Root{
 var imeiBlock:some View{
  VStack(alignment:.leading,spacing:8){let n=(clean(m.raw["AT+CGSN"] ?? "").first ?? "").filter{$0.isASCII && $0.isNumber};if n.count==15{if m.reveal{IMEIBarcode(number:n)}else{Action(title:"显示 IMEI 条码"){m.reveal=true}}}}
 }
 var smsPage:some View{MessagesView(m:m){n in m.callNumber=n;page=5}}
 var callPage:some View{quietCall}
}
struct SendDraft:Identifiable{let id=UUID();let number:String;let body:String;let method:String}
