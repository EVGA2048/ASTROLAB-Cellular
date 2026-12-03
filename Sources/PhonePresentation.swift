import Foundation
import SwiftUI

enum PhonePresentation {
 static func normalized(_ raw:String)->String{
  let mapped=raw.unicodeScalars.map{u -> String in
   if (0xFF10...0xFF19).contains(u.value),let a=UnicodeScalar(u.value-0xFEE0){return String(a)}
   switch u.value{case 0xFF0B:return "+";case 0xFF08:return "(";case 0xFF09:return ")";case 0xFF0D:return "-";default:return String(u)}
  }.joined()
  let cleaned=mapped.filter{!$0.isWhitespace && !"()-\u{2010}\u{2011}\u{2012}\u{2013}\u{2014}\u{2212}".contains($0)}
  return cleaned.hasPrefix("00") && cleaned.count>2 ? "+"+cleaned.dropFirst(2):cleaned
 }
 static func display(_ raw:String,mcc:String="")->String{
  let n=normalized(raw)
  guard SMSCodec.validNumber(n) else{return raw}
  func group(_ s:String,_ widths:[Int],separator:String=" ")->String{
   var rest=s[...],parts:[String]=[]
   for w in widths where !rest.isEmpty{parts.append(String(rest.prefix(w)));rest=rest.dropFirst(min(w,rest.count))}
   if !rest.isEmpty{parts.append(String(rest))}
   return parts.joined(separator:separator)
  }
  func mobileCN(_ s:String)->Bool{s.count==11 && s.hasPrefix("1") && s.dropFirst().first.map{"3456789".contains($0)}==true}
  if n.hasPrefix("+86"){
   let local=String(n.dropFirst(3))
   if mobileCN(local){return "+86 "+group(local,[3,4,4])}
   return local.isEmpty ? "+86":"+86 "+local
  }
  if n.hasPrefix("+7"),n.count==12{
   let d=String(n.dropFirst(2));return "+7 ("+String(d.prefix(3))+") "+group(String(d.dropFirst(3)),[3,2,2],separator:"-")
  }
  if n.hasPrefix("+1"),n.count==12{
   let d=String(n.dropFirst(2));return "+1 ("+String(d.prefix(3))+") "+group(String(d.dropFirst(3)),[3,4],separator:"-")
  }
  if !n.hasPrefix("+"),["460","461"].contains(mcc),mobileCN(n){return group(n,[3,4,4])}
  if !n.hasPrefix("+"),n.count==10,(["310","311","312","313","314","315","316","302"].contains(mcc) || raw.contains("(") || raw.contains("（")){
   return "("+String(n.prefix(3))+") "+group(String(n.dropFirst(3)),[3,4],separator:"-")
  }
  if !n.hasPrefix("+"),mcc=="250",n.count==11,n.hasPrefix("89"){
   let d=String(n.dropFirst());return "8 ("+String(d.prefix(3))+") "+group(String(d.dropFirst(3)),[3,2,2],separator:"-")
  }
  // Leave other numbering plans and explicit area-code formatting intact.
  return raw
 }
 static let detector=try? NSDataDetector(types:NSTextCheckingResult.CheckingType.phoneNumber.rawValue)
 static let international=try? NSRegularExpression(pattern:#"(?<![\p{L}\d+])(?:[+＋][0-9０-９]{1,3}[ \u00A0]?(?:[(（][0-9０-９]{2,4}[)）][ \u00A0]?)?[0-9０-９](?:[0-9０-９ \u00A0\-‐‑]{5,20})[0-9０-９])(?![\p{L}\d])"#)
 static func links(_ text:String,outgoing:Bool,dark:Bool)->AttributedString{
  let ns=text as NSString
  let whole=NSRange(location:0,length:ns.length)
  var matches:[NSRange]=[]
  for hit in detector?.matches(in:text,range:whole) ?? []{matches.append(hit.range)}
  for hit in international?.matches(in:text,range:whole) ?? [] where !matches.contains(where:{NSIntersectionRange($0,hit.range).length>0}){matches.append(hit.range)}
  var result=AttributedString(text)
  for r in matches{
   let number=normalized(ns.substring(with:r))
   guard SMSCodec.validNumber(number),number.filter(\.isNumber).count>=7,let sr=Range(r,in:text),let ar=Range(sr,in:result),let url=URL(string:"wwan-phone:"+number) else{continue}
   result[ar].link=url
   result[ar].foregroundColor=outgoing ? .white : dark ? Color(red:0.52,green:0.68,blue:1):blue
   result[ar].underlineStyle = .single
  }
  return result
 }
}
