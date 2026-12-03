import Foundation

enum MessageIdentity {
 // Only merge national formats where the SIM's home numbering plan is known.
 static func key(_ raw:String,mcc:String)->String{
  let n=SMSCodec.normalized(raw)
  guard SMSCodec.validNumber(n) else{return raw.trimmingCharacters(in:.whitespacesAndNewlines)}
  guard !n.hasPrefix("+") else{return n}
  if ["460","461"].contains(mcc),n.count==11,n.hasPrefix("1"),let second=n.dropFirst().first,("3"..."9").contains(String(second)){return "+86"+n}
  if mcc=="250",n.count==11,n.hasPrefix("8"){return "+7"+n.dropFirst()}
  if mcc=="250",n.count==10,n.hasPrefix("9"){return "+7"+n}
  return n
 }
 static func utc(_ date:Date)->String{
  ISO8601DateFormatter().string(from:date).replacingOccurrences(of:"T",with:" ").replacingOccurrences(of:"Z",with:" UTC")
 }
 static func timestamp(_ bytes:[UInt8])->String{
  guard bytes.count==7 else{return ""}
  let digits=bytes.prefix(6).map{(Int($0&15),Int($0>>4))}
  guard digits.allSatisfy({$0.0<=9 && $0.1<=9}),bytes[6]>>4<=9 else{return ""}
  let t=digits.map{$0.0*10+$0.1}
  let quarters=Int(bytes[6]&7)*10+Int(bytes[6]>>4)
  guard quarters<=56,let tz=TimeZone(secondsFromGMT:quarters*900*((bytes[6]&8)==0 ? 1:-1)) else{return ""}
  var cal=Calendar(identifier:.gregorian);cal.timeZone=tz
  let c=DateComponents(calendar:cal,timeZone:tz,year:2000+t[0],month:t[1],day:t[2],hour:t[3],minute:t[4],second:t[5])
  guard let d=cal.date(from:c) else{return ""}
  return utc(d)
 }
 static func parse(_ value:String)->Date?{
  guard value.hasSuffix(" UTC") else{return nil}
  return ISO8601DateFormatter().date(from:String(value.dropLast(4)).replacingOccurrences(of:" ",with:"T")+"Z")
 }
 static func display(_ value:String,day:Bool=false)->String{
  guard let d=parse(value) else{return day ? String(value.prefix(10)):value.count>=16 ? String(value.dropFirst(5).prefix(11)):value}
  let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone = .current;f.dateFormat=day ? "yyyy-MM-dd":"MM-dd HH:mm"
  return f.string(from:d)
 }
}
extension Store {
 var homeMCC:String{
  let s=clean(raw["AT+CIMI"] ?? "").first ?? ""
  let n=s.filter{$0.isASCII && $0.isNumber}
  return n.count>=14 ? String(n.prefix(3)):""
 }
 func conversationKey(_ number:String)->String{MessageIdentity.key(number,mcc:homeMCC)}
 func thread(_ key:String)->[MessageRow]{allMessages.filter{conversationKey($0.number)==key}}
 func replyAddress(_ key:String)->String{
  let rows=thread(key)
  // Prefer the last submitted outgoing address; do not rewrite the dialled number.
  return rows.first(where:{$0.outgoing && $0.state=="已提交"})?.number ?? rows.first?.number ?? key
 }
}
