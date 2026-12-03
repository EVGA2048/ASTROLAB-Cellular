import SwiftUI
import Foundation

struct TrafficReading:Sendable {
 let name:String
 let registryID:UInt64
 let rx:UInt64
 let tx:UInt64
 let time:TimeInterval
}
enum TrafficProbe {
 static func run(_ path:String,_ args:[String])->Data?{
  let p=Process(),pipe=Pipe()
  p.executableURL=URL(fileURLWithPath:path);p.arguments=args;p.standardOutput=pipe;p.standardError=FileHandle.nullDevice
  do{try p.run()}catch{return nil}
  let data=pipe.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
  return p.terminationStatus==0 ? data:nil
 }
 static func identity(_ data:Data)->(String,UInt64)?{
  guard let plist=try? PropertyListSerialization.propertyList(from:data,options:[],format:nil)else{return nil}
  var found:[String:UInt64]=[:]
  func walk(_ v:Any){
   if let a=v as? [Any]{a.forEach(walk);return}
   guard let d=v as? [String:Any]else{return}
   if let n=d["BSD Name"] as? String,n.hasPrefix("en"),let id=(d["IORegistryEntryID"] as? NSNumber)?.uint64Value{found[n]=id}
   if let children=d["IORegistryEntryChildren"]{walk(children)}
  }
  walk(plist)
  guard found.count==1,let x=found.first else{return nil}
  return(x.key,x.value)
 }
 static func counters(_ s:String,name:String)->(UInt64,UInt64)?{
  // Only the link-layer row: IPv4/IPv6 rows repeat the same totals.
  for row in s.split(whereSeparator:\.isNewline){
   let p=row.split(whereSeparator:\.isWhitespace)
   guard p.count>=10,String(p[0])==name || String(p[0])==name+"*",p[2].hasPrefix("<Link#") else{continue}
   let a=Array(p.suffix(7))
   if let rx=UInt64(a[2]),let tx=UInt64(a[5]){return(rx,tx)}
  }
  return nil
 }
 static func sample()->TrafficReading?{
  guard let data=run("/usr/sbin/ioreg",["-a","-r","-n","RM500U-CNV","-l","-w0"]),let (name,id)=identity(data),
        let net=run("/usr/sbin/netstat",["-ibn"]),let (rx,tx)=counters(String(decoding:net,as:UTF8.self),name:name),
        let confirm=run("/usr/sbin/ioreg",["-a","-r","-n","RM500U-CNV","-l","-w0"]),let current=identity(confirm),current.0==name,current.1==id else{return nil}
  return TrafficReading(name:name,registryID:id,rx:rx,tx:tx,time:ProcessInfo.processInfo.systemUptime)
 }
}
struct TrafficPoint:Sendable{
 let time:TimeInterval
 let rx:Double // bit/s
 let tx:Double
}
@MainActor final class TrafficMonitor:ObservableObject {
 @Published private(set) var interface:String?
 @Published private(set) var history:[TrafficPoint]=[]
 @Published private(set) var rxRate:Double?
 @Published private(set) var txRate:Double?
 @Published private(set) var totalRX:UInt64=0
 @Published private(set) var totalTX:UInt64=0
 private var previous:TrafficReading?
 private var started=false
 func run()async{
  guard !started else{return}
  started=true;defer{started=false}
  while !Task.isCancelled{
   let s=await Task.detached(priority:.utility){TrafficProbe.sample()}.value
   if Task.isCancelled{break}
   accept(s)
   try? await Task.sleep(nanoseconds:1_000_000_000)
  }
 }
 func accept(_ s:TrafficReading?){
  guard let s=s else{interface=nil;previous=nil;history=[];rxRate=nil;txRate=nil;totalRX=0;totalTX=0;return}
  interface=s.name
  defer{previous=s}
  guard let p=previous,p.name==s.name,p.registryID==s.registryID,s.rx>=p.rx,s.tx>=p.tx else{history=[];rxRate=nil;txRate=nil;totalRX=0;totalTX=0;return}
  let elapsed=s.time-p.time
  guard elapsed>0 else{return}
  let rx=s.rx-p.rx,tx=s.tx-p.tx
  totalRX+=rx;totalTX+=tx
  // Do not show a fictitious instantaneous burst after sleep or a long gap.
  if elapsed>5{history=[];rxRate=nil;txRate=nil;return}
  let down=Double(rx)*8/elapsed,up=Double(tx)*8/elapsed
  rxRate=down;txRate=up
  history.append(TrafficPoint(time:s.time,rx:down,tx:up))
  history.removeAll{$0.time<s.time-60}
 }
 func resetTotals(){totalRX=0;totalTX=0}
 static func speed(_ n:Double?)->String{
  guard let n=n else{return "—"}
  if n>=1e9{return String(format:"%.2f Gbps",n/1e9)}
  if n>=1e6{return String(format:"%.2f Mbps",n/1e6)}
  if n>=1e3{return String(format:"%.1f kbps",n/1e3)}
  return String(format:"%.0f bps",n)
 }
 static func size(_ n:UInt64)->String{
  let v=Double(n)
  if v>=1e9{return String(format:"%.2f GB",v/1e9)}
  if v>=1e6{return String(format:"%.2f MB",v/1e6)}
  if v>=1e3{return String(format:"%.1f KB",v/1e3)}
  return "\(n) B"
 }
}
struct TrafficView:View{
 @ObservedObject var monitor:TrafficMonitor
 @Environment(\.colorScheme) var scheme
 private var upColor:Color{scheme == .dark ? Color(red:0.59,green:0.78,blue:0.96):Color(red:0.32,green:0.55,blue:0.68)}
 private var downColor:Color{scheme == .dark ? Color(red:0.43,green:0.56,blue:1):blue}
 private var ceiling:Double{
  let maxRate=max(1000,monitor.history.map{max($0.rx,$0.tx)}.max() ?? 0)
  let power=pow(10,floor(log10(maxRate)))
  let scaled=maxRate/power
  return (scaled<=1 ? 1:scaled<=2 ? 2:scaled<=5 ? 5:10)*power
 }
 var body:some View{
  VStack(alignment:.leading,spacing:12){
   HStack{Text("流量").font(.system(size:13,weight:.semibold));Spacer();if let n=monitor.interface{Text(n).font(.system(size:11,design:.monospaced)).foregroundStyle(.secondary)}}
   Divider()
   if monitor.interface != nil{
    HStack(spacing:24){
     rate("下载",monitor.rxRate,color:downColor,icon:"arrow.down")
     rate("上传",monitor.txRate,color:upColor,icon:"arrow.up")
     Spacer(minLength:0)
    }
    HStack(alignment:.top,spacing:8){
     VStack(alignment:.trailing){Text(TrafficMonitor.speed(ceiling));Spacer();Text(TrafficMonitor.speed(ceiling/2));Spacer();Text("0")}.font(.system(size:10)).foregroundStyle(.secondary).monospacedDigit().frame(width:70,height:102)
     VStack(spacing:4){
      Canvas{ctx,size in
       for fraction in [0.0,0.5,1.0]{
        var p=Path();p.move(to:CGPoint(x:0,y:size.height*fraction));p.addLine(to:CGPoint(x:size.width,y:size.height*fraction))
        ctx.stroke(p,with:.color(Color.primary.opacity(0.12)),lineWidth:0.6)
       }
       guard let last=monitor.history.last else{return}
       for download in [true,false]{
        var path=Path()
        for (i,p) in monitor.history.enumerated(){
         let x=size.width*max(0,min(1,1-(last.time-p.time)/60))
         let y=size.height*(1-max(0,min(1,(download ? p.rx:p.tx)/ceiling)))
         if i==0{path.move(to:CGPoint(x:x,y:y))}else{path.addLine(to:CGPoint(x:x,y:y))}
        }
        ctx.stroke(path,with:.color(download ? downColor:upColor),style:StrokeStyle(lineWidth:1.7,lineCap:.round,lineJoin:.round))
       }
      }.frame(height:102).accessibilityLabel("最近60秒上下行速率")
      HStack{Text("60 秒前");Spacer();Text("现在")}.font(.system(size:10)).foregroundStyle(.secondary)
     }
    }
    HStack(spacing:15){
     Text("本次监测").foregroundStyle(.secondary)
     Text("↓ "+TrafficMonitor.size(monitor.totalRX)).monospacedDigit()
     Text("↑ "+TrafficMonitor.size(monitor.totalTX)).monospacedDigit()
     Spacer()
     Button("清零"){monitor.resetTotals()}.buttonStyle(.borderless).help("仅清零软件内本次累计")
    }.font(.system(size:12))
   }else{
    Text("当前未检测到模块的 macOS 网络接口，无法统计流量。").font(.system(size:12)).foregroundStyle(.secondary)
   }
  }
 }
 func rate(_ label:String,_ value:Double?,color:Color,icon:String)->some View{
  HStack(alignment:.firstTextBaseline,spacing:7){
   Image(systemName:icon).font(.system(size:12,weight:.medium)).foregroundStyle(color)
   VStack(alignment:.leading,spacing:3){Text(label).font(.system(size:11)).foregroundStyle(.secondary);Text(TrafficMonitor.speed(value)).font(.system(size:20,weight:.medium)).monospacedDigit()}
  }.frame(minWidth:132,alignment:.leading)
 }
}
