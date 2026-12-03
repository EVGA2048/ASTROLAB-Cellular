import SwiftUI
import AVFoundation
import CoreAudio
import AudioToolbox
import AppKit

struct AudioEndpoint:Identifiable {
 let id:AudioDeviceID
 let name:String
 let uid:String
 let manufacturer:String
 let input:Bool
 let output:Bool
 var modem:Bool{let s=(name+" "+uid+" "+manufacturer).lowercased();return s.contains("quectel") || s.contains("rm500") || s.contains("2c7c") || s.contains("unisoc")}
}
enum AudioHardware {
 static func string(_ id:AudioDeviceID,_ selector:AudioObjectPropertySelector)->String{
  var a=AudioObjectPropertyAddress(mSelector:selector,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
  var v:CFString?;var n=UInt32(MemoryLayout<CFString?>.size)
  let e=withUnsafeMutablePointer(to:&v){AudioObjectGetPropertyData(id,&a,0,nil,&n,$0)}
  return e==0 ? (v as String? ?? ""):""
 }
 static func has(_ id:AudioDeviceID,_ scope:AudioObjectPropertyScope)->Bool{
  var a=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyStreams,mScope:scope,mElement:kAudioObjectPropertyElementMain);var n:UInt32=0
  return AudioObjectGetPropertyDataSize(id,&a,0,nil,&n)==0 && n>0
 }
 static func devices()->[AudioEndpoint]{
  var a=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDevices,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
  var n:UInt32=0;guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject),&a,0,nil,&n)==0 else{return []}
  guard n>0 else{return []};var ids=[AudioDeviceID](repeating:0,count:Int(n)/MemoryLayout<AudioDeviceID>.size)
  let result=ids.withUnsafeMutableBytes{AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&a,0,nil,&n,$0.baseAddress!)};guard result==0 else{return []}
  return ids.map{AudioEndpoint(id:$0,name:string($0,kAudioObjectPropertyName),uid:string($0,kAudioDevicePropertyDeviceUID),manufacturer:string($0,kAudioObjectPropertyManufacturer),input:has($0,kAudioDevicePropertyScopeInput),output:has($0,kAudioDevicePropertyScopeOutput))}
 }
 static func defaultID(_ input:Bool)->AudioDeviceID{
  var a=AudioObjectPropertyAddress(mSelector:input ? kAudioHardwarePropertyDefaultInputDevice:kAudioHardwarePropertyDefaultOutputDevice,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
  var id:AudioDeviceID=0;var n=UInt32(MemoryLayout<AudioDeviceID>.size)
  _=AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&a,0,nil,&n,&id);return id
 }
}
@MainActor final class CallAudio:ObservableObject{
 @Published var endpoints:[AudioEndpoint]=[]
 @Published var modemIn:AudioDeviceID=0
 @Published var modemOut:AudioDeviceID=0
 @Published var mic:AudioDeviceID=0
 @Published var speaker:AudioDeviceID=0
 @Published var running=false
 @Published var starting=false
 @Published var recording=false
 @Published var muted=false
 @Published var status=""
 @Published var autoConnect=true
 @Published var attempted=false
 @Published var meterUp="—"
 @Published var meterDown="—"
 @Published var lastFolder:URL?
 var up:AudioRoute?,down:AudioRoute?
 func refresh(){
  let old=[modemIn,modemOut,mic,speaker];endpoints=AudioHardware.devices();if running && old.contains(where:{id in !endpoints.contains(where:{$0.id==id})}){stop();status="音频设备已断开"}
  let mod=endpoints.filter(\.modem)
  if !endpoints.contains(where:{$0.id==modemIn && $0.input}){modemIn=mod.first(where:{$0.input})?.id ?? 0}
  if !endpoints.contains(where:{$0.id==modemOut && $0.output}){modemOut=mod.first(where:{$0.output})?.id ?? 0}
  let defIn=AudioHardware.defaultID(true),defOut=AudioHardware.defaultID(false)
  if !endpoints.contains(where:{$0.id==mic && $0.input}){mic=endpoints.first(where:{$0.id==defIn && !$0.modem})?.id ?? endpoints.first(where:{$0.input && !$0.modem})?.id ?? 0}
  if !endpoints.contains(where:{$0.id==speaker && $0.output}){speaker=endpoints.first(where:{$0.id==defOut && !$0.modem})?.id ?? endpoints.first(where:{$0.output && !$0.modem})?.id ?? 0}
  if running && !valid{stop();status="音频设备已断开"}
 }
 var valid:Bool{modemIn != 0 && modemOut != 0 && mic != 0 && speaker != 0 && modemIn != mic && modemOut != speaker && endpoints.contains(where:{$0.id==modemIn && $0.input}) && endpoints.contains(where:{$0.id==modemOut && $0.output}) && endpoints.contains(where:{$0.id==mic && $0.input}) && endpoints.contains(where:{$0.id==speaker && $0.output})}
 func updateMeters(){meterUp=up?.report() ?? "—";meterDown=down?.report() ?? "—"}
 func start()async{
  guard !running,!starting else{return};starting=true;defer{starting=false};refresh();guard valid else{status="未检测到可用的双向 USB 音频设备";return}
  guard await AVCaptureDevice.requestAccess(for:.audio) else{status="请在系统设置中允许麦克风权限";return}
  let u=AudioRoute(),d=AudioRoute()
  do{try u.configure(from:mic,to:modemOut);try d.configure(from:modemIn,to:speaker);up=u;down=d;running=true;muted=false;status="音频桥接运行中";updateMeters()}
  catch{u.stop();d.stop();status=error.localizedDescription}
 }
 func stop(){stopRecording();up?.stop();down?.stop();up=nil;down=nil;meterUp="—";meterDown="—";running=false;muted=false;if status=="音频桥接运行中"{status="音频已断开"}}
 func toggleMute(){muted.toggle();up?.setMuted(muted)}
 func record(){
  guard running,!recording,let u=up,let d=down else{return}
  let folder=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/ASTROLAB WWAN/Recordings").appendingPathComponent(ISO8601DateFormatter().string(from:Date()).replacingOccurrences(of:":",with:"-")+"-"+UUID().uuidString.prefix(6))
  do{try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true);let a=try u.makeFile(folder.appendingPathComponent("Uplink.caf")),b=try d.makeFile(folder.appendingPathComponent("Downlink.caf"));u.setFile(a);d.setFile(b);lastFolder=folder;recording=true;status="录音中 · 双轨 CAF"}catch{status=error.localizedDescription}
 }
 func stopRecording(){up?.setFile(nil);down?.setFile(nil);if recording{status="录音已保存"};recording=false}
}
extension Root {
 func connectCallAudio()async{
  audio.refresh();guard !audio.running,!audio.starting else{return}
  audio.attempted=true
  while m.polling{if Task.isCancelled{return};try? await Task.sleep(nanoseconds:50_000_000)}
  guard !m.busy,m.connected,!m.calls.isEmpty,audio.valid else{audio.status="通话未建立或音频设备未就绪";return}
  m.busy=true
  let c="AT+QPCMV=1,2"
  let r=await Task.detached{()->Reply in
   let q=Transport.run(["AT+QPCMV?"])
   if value(q.values["AT+QPCMV?"] ?? "","+QPCMV:")=="1,2"{return Reply(values:[c:"OK"])}
   return Transport.run([c])
  }.value
  m.busy=false
  guard ok(r.values[c] ?? "") else{audio.status="USB 语音通道启用失败："+(r.values[c] ?? r.error);return}
  guard await AVCaptureDevice.requestAccess(for:.audio) else{audio.status="请允许麦克风权限";return}
  await m.pollCalls();guard m.connected,!m.calls.isEmpty else{return}
  await audio.start()
  if m.calls.isEmpty || !m.connected{audio.stop()}
 }
 func autoCallAudio()async{
  audio.updateMeters()
  if m.calls.isEmpty{if ok(m.raw["AT+CLCC"] ?? ""){audio.attempted=false;if audio.running{audio.stop()}};return}
  guard audio.autoConnect,!audio.attempted,!audio.running,!audio.starting,!m.busy,!m.polling,m.calls.contains(where:{$0.count>2 && ["0","2","3"].contains($0[2])}) else{return}
  await connectCallAudio()
 }
 var audioPanel:some View{
  SectionBox(title:"音频"){
   HStack{Text(audio.running ? "已连接":audio.valid ? "设备就绪":"未检测到 USB 音频").font(.system(size:12)).foregroundStyle(.secondary);Spacer();Toggle("自动连接",isOn:$audio.autoConnect).toggleStyle(.checkbox).font(.system(size:12))}
   HStack(spacing:8){
    Action(title:audio.running ? "断开":"连接",disabled:audio.starting || (!audio.running && (!audio.valid || !m.connected || m.calls.isEmpty))){if audio.running{audio.attempted=true;audio.stop()}else{Task{await connectCallAudio()}}}
    Action(title:audio.muted ? "取消静音":"静音",disabled:!audio.running){audio.toggleMute()}
    Action(title:audio.recording ? "停止录音":"录音",primary:audio.recording,disabled:!audio.running || (!audio.recording && !m.calls.contains{$0.count>2 && $0[2]=="0"})){if audio.recording{audio.stopRecording()}else{recordConfirm=true}}
    if let url=audio.lastFolder{Button{NSWorkspace.shared.open(url)}label:{Image(systemName:"folder")}.help("打开录音目录")}
   }
   if audio.running{KV(key:"上行",val:audio.meterUp);KV(key:"下行",val:audio.meterDown)}
   if !audio.status.isEmpty && audio.status != "音频桥接运行中"{Text(audio.status).font(.system(size:12)).foregroundStyle(.secondary).textSelection(.enabled)}
   Details(title:"音频设备"){
    Picker("麦克风",selection:$audio.mic){Text("未选择").tag(AudioDeviceID(0));ForEach(audio.endpoints.filter(\.input)){Text($0.name).tag($0.id)}}.disabled(audio.running)
    Picker("扬声器",selection:$audio.speaker){Text("未选择").tag(AudioDeviceID(0));ForEach(audio.endpoints.filter(\.output)){Text($0.name).tag($0.id)}}.disabled(audio.running)
    Picker("模块输入",selection:$audio.modemIn){Text("未选择").tag(AudioDeviceID(0));ForEach(audio.endpoints.filter(\.input)){Text($0.name).tag($0.id)}}.disabled(audio.running)
    Picker("模块输出",selection:$audio.modemOut){Text("未选择").tag(AudioDeviceID(0));ForEach(audio.endpoints.filter(\.output)){Text($0.name).tag($0.id)}}.disabled(audio.running)
    HStack{Action(title:"检测设备"){audio.refresh()};Spacer();Action(title:"启用 UAC…",disabled:locked){m.ask("启用 USB 音频","保存 USB 音频接口配置，模块重新插拔后生效。",["AT+QCFG=\"usbcfg\",0x2c7c,0x0900,1,1,1,1,1,0,1","AT+QPCMV=1,2"],reload:true)}}
   }
  }
 }

}
extension Store {
 var signalLevel:Int{
  let r=fields(value(raw["AT+QENG=\"servingcell\""] ?? "","+QENG:"))
  if r.count>13,r[2]=="NR5G-SA",let db=Int(r[12]),(-156 ... -31).contains(db){return db >= -85 ? 5:db >= -95 ? 4:db >= -105 ? 3:db >= -115 ? 2:1}
  if let s=signal{return s==0 ? 0:min(5,max(1,(s+5)/6))}
  return 0
 }
}
struct CellSignal:View{
 let level:Int
 var body:some View{GeometryReader{g in HStack(alignment:.bottom,spacing:g.size.width*0.06){ForEach(0..<5){i in Rectangle().fill(i<level ? Color.primary:Color.primary.opacity(0.13)).frame(width:g.size.width*0.15,height:g.size.height*CGFloat(i+1)/5)}}.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottom)}.accessibilityLabel("蜂窝信号 \(level) 格")}
}
