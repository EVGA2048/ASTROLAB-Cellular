import SwiftUI
import Foundation

enum USBModeProbe {
 static func detect()->Int?{
  let p=Process(),pipe=Pipe()
  p.executableURL=URL(fileURLWithPath:"/usr/sbin/ioreg");p.arguments=["-a","-r","-n","RM500U-CNV","-l","-w0"];p.standardOutput=pipe;p.standardError=FileHandle.nullDevice
  do{try p.run()}catch{return nil}
  let data=pipe.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
  guard p.terminationStatus==0,let plist=try? PropertyListSerialization.propertyList(from:data,options:[],format:nil)else{return nil}
  func walk(_ obj:Any)->Int?{
   if let a=obj as? [Any]{for x in a{if let n=walk(x){return n}}}
   if let d=obj as? [String:Any]{
    if let c=(d["bInterfaceClass"] as? NSNumber)?.intValue,let s=(d["bInterfaceSubClass"] as? NSNumber)?.intValue{
     let proto=(d["bInterfaceProtocol"] as? NSNumber)?.intValue ?? 0
     if c==2{if s==14{return 2};if s==6{return 1};if s==13{return 5}}
     if (c==224 && s==1 && proto==3) || (c==2 && s==2 && proto==255){return 3}
    }
    if let children=d["IORegistryEntryChildren"]{return walk(children)}
   };return nil
  }
  return walk(plist)
 }
}
extension Store {
 var configuredMode:Int?{Int(fields(value(raw[usb] ?? "","+QCFG:")).last ?? "")}
 var configuredName:String{configuredMode.flatMap{modeNames[$0]} ?? "—"}
 var activeName:String{activeUSBMode.flatMap{modeNames[$0]} ?? "待确认"}
 var modeNeedsRestart:Bool{if let a=activeUSBMode,let c=configuredMode{return a != c};return usbModePending}
 func applyUSBMode(_ target:Int)async{
  while polling{if Task.isCancelled{return};try? await Task.sleep(nanoseconds:50_000_000)}
  guard connected,!busy,modeNames[target] != nil else{return}
  busy=true;error="";status="";usbModeNote=""
  let cmd=usb+",\(target)"
  let result=await Task.detached{Transport.run([cmd,usb])}.value
  busy=false
  guard result.error.isEmpty,ok(result.values[cmd] ?? ""),let check=result.values[usb],ok(check),Int(fields(value(check,"+QCFG:")).last ?? "")==target else{
   error="USB 模式写入未确认："+(result.error.isEmpty ? (result.values[cmd] ?? "无响应"):result.error);return
  }
  raw[usb]=check;mode=target;usbModePending=activeUSBMode != target
  if usbModePending{
   usbModeNote="配置已保存，重启模块后生效"
   pending=Change(title:"USB 模式已保存",detail:"\(modeNames[target] ?? "") 将在模块重启后生效。重启会暂时中断蜂窝网络。",commands:["AT+CFUN=1,1"],reload:false,rebootOffer:true)
  }else{usbModeNote="已恢复正在使用的模式，无需重启"}
 }
 func rebootModule()async{
  while polling{if Task.isCancelled{return};try? await Task.sleep(nanoseconds:50_000_000)}
  guard connected,!busy else{return}
  busy=true;error="";status="";usbModeNote="正在等待模块重新连接…";rebooting=true
  let r=await Task.detached{Transport.run(["AT+CFUN=1,1"])}.value
  busy=false
  if let response=r.values["AT+CFUN=1,1"],response.contains("ERROR"){
   rebooting=false;error=response;usbModeNote="重启指令失败";return
  }
  connected=false;activeUSBMode=nil
  for _ in 0..<12{
   try? await Task.sleep(nanoseconds:1_500_000_000)
   if Task.isCancelled{return}
   await read(true,background:true)
   if connected,let a=activeUSBMode,a==configuredMode{usbModePending=false;rebooting=false;usbModeNote="模块已连接，模式已生效";return}
  }
  rebooting=false;usbModeNote="尚未确认重新枚举，请刷新或重新插拔模块"
 }
}
struct AstroTile:Shape{
 func path(in r:CGRect)->Path{
  let k=min(r.width,r.height)*0.20
  var p=Path()
  p.move(to:CGPoint(x:r.minX+k,y:r.minY));p.addLine(to:CGPoint(x:r.maxX-k,y:r.minY));p.addQuadCurve(to:CGPoint(x:r.maxX,y:r.minY+k),control:CGPoint(x:r.maxX,y:r.minY));p.addLine(to:CGPoint(x:r.maxX,y:r.maxY));p.addLine(to:CGPoint(x:r.minX+k,y:r.maxY));p.addQuadCurve(to:CGPoint(x:r.minX,y:r.maxY-k),control:CGPoint(x:r.minX,y:r.maxY));p.addLine(to:CGPoint(x:r.minX,y:r.minY+k));p.addQuadCurve(to:CGPoint(x:r.minX+k,y:r.minY),control:CGPoint(x:r.minX,y:r.minY));p.closeSubpath();return p
 }
}
