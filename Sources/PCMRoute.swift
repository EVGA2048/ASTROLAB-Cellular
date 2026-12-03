import Foundation
import AudioToolbox
import CoreAudio
import AVFoundation

// Four independently bound AudioQueues: one capture and one playback per direction.
final class AudioRoute {
 private let lock=NSLock()
 private var input:AudioQueueRef?,output:AudioQueueRef?
 private var ring=[Int16](repeating:0,count:3200),readIndex=0,writeIndex=0,count=0
 private var active=false,muted=false
 private var file:AVAudioFile?
 private var frames:UInt64=0
 private var peak:Int=0
 private var underruns=0
 private var callbackError:OSStatus=0
 private let blockFrames=160
 private let format=AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:8000,channels:1,interleaved:true)!
 private let inWork=DispatchQueue(label:"wwan.pcm.capture",qos:.userInitiated)
 private let outWork=DispatchQueue(label:"wwan.pcm.playback",qos:.userInitiated)
 private func check(_ code:OSStatus,_ name:String)throws{
  if code != 0{throw NSError(domain:"WWAN.PCM",code:Int(code),userInfo:[NSLocalizedDescriptionKey:"\(name)失败 (\(code))"])}
 }
 private func bind(_ q:AudioQueueRef,_ id:AudioDeviceID)throws{
  let uid=AudioHardware.string(id,kAudioDevicePropertyDeviceUID)
  guard !uid.isEmpty else{throw NSError(domain:"WWAN.PCM",code:1,userInfo:[NSLocalizedDescriptionKey:"设备 UID 不可用"])}
  var wanted=uid as CFString
  try check(withUnsafePointer(to:&wanted){AudioQueueSetProperty(q,kAudioQueueProperty_CurrentDevice,$0,UInt32(MemoryLayout<CFString>.size))},"选择音频设备")
  var actual:CFString?;var size=UInt32(MemoryLayout<CFString?>.size)
  try check(withUnsafeMutablePointer(to:&actual){AudioQueueGetProperty(q,kAudioQueueProperty_CurrentDevice,$0,&size)},"验证音频设备")
  guard actual as String? == uid else{throw NSError(domain:"WWAN.PCM",code:2,userInfo:[NSLocalizedDescriptionKey:"音频设备绑定不匹配"])}
 }
 func prepare(from:AudioDeviceID,to:AudioDeviceID)throws{
  var desc=format.streamDescription.pointee
  var capture:AudioQueueRef?,playback:AudioQueueRef?
  try check(AudioQueueNewInputWithDispatchQueue(&capture,&desc,0,inWork){[weak self] q,b,_,_,_ in self?.captured(q,b)},"创建采集队列")
  input=capture
  try check(AudioQueueNewOutputWithDispatchQueue(&playback,&desc,0,outWork){[weak self] q,b in self?.render(q,b)},"创建播放队列")
  output=playback
  guard let iq=input,let oq=output else{throw NSError(domain:"WWAN.PCM",code:3,userInfo:[NSLocalizedDescriptionKey:"音频队列缺失"])}
  try bind(iq,from);try bind(oq,to)
  // Confirm both queue client formats, independent of hardware sample rate.
  for q in [iq,oq]{var got=AudioStreamBasicDescription();var n=UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
   try check(AudioQueueGetProperty(q,kAudioQueueProperty_StreamDescription,&got,&n),"获取 PCM 格式")
   guard got.mSampleRate==8000,got.mChannelsPerFrame==1,got.mBytesPerFrame==2 else{throw NSError(domain:"WWAN.PCM",code:4,userInfo:[NSLocalizedDescriptionKey:"音频队列未接受 8kHz 单声道 PCM"])}
  }
  for _ in 0..<4{
   var b:AudioQueueBufferRef?
   try check(AudioQueueAllocateBuffer(iq,UInt32(blockFrames*2),&b),"分配采集缓存")
   if let b=b{try check(AudioQueueEnqueueBuffer(iq,b,0,nil),"提交采集缓存")}
   b=nil
   try check(AudioQueueAllocateBuffer(oq,UInt32(blockFrames*2),&b),"分配播放缓存")
   if let b=b{b.pointee.mAudioDataByteSize=UInt32(blockFrames*2);memset(b.pointee.mAudioData,0,blockFrames*2);try check(AudioQueueEnqueueBuffer(oq,b,0,nil),"提交播放缓存")}
  }
 }
 func configure(from:AudioDeviceID,to:AudioDeviceID)throws{
  do{try prepare(from:from,to:to);guard let iq=input,let oq=output else{return}
   lock.lock();active=true;lock.unlock()
   try check(AudioQueueStart(oq,nil),"启动播放")
   try check(AudioQueueStart(iq,nil),"启动采集")
  }catch{stop();throw error}
 }
 private func captured(_ q:AudioQueueRef,_ b:AudioQueueBufferRef){
  lock.lock()
  guard active else{lock.unlock();return}
  let n=Int(b.pointee.mAudioDataByteSize)/2
  let source=b.pointee.mAudioData.assumingMemoryBound(to:Int16.self)
  frames+=UInt64(n)
  var maxValue=0
  for i in 0..<n{
   let sample=muted ? Int16(0):source[i]
   maxValue=max(maxValue,abs(Int(sample)))
   if count==ring.count{readIndex=(readIndex+1)%ring.count;count-=1}
   ring[writeIndex]=sample;writeIndex=(writeIndex+1)%ring.count;count+=1
  }
  peak=max(peak,maxValue)
  if n>0,let f=file,let pcm=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(n)){
   pcm.frameLength=AVAudioFrameCount(n)
   if let target=pcm.int16ChannelData?[0]{if muted{memset(target,0,n*2)}else{memcpy(target,source,n*2)};do{try f.write(from:pcm)}catch{callbackError = -1}}
  }
  let result=AudioQueueEnqueueBuffer(q,b,0,nil);if result != 0{callbackError=result}
  lock.unlock()
 }
 private func render(_ q:AudioQueueRef,_ b:AudioQueueBufferRef){
  lock.lock()
  guard active else{lock.unlock();return}
  let n=Int(b.pointee.mAudioDataBytesCapacity)/2
  let target=b.pointee.mAudioData.assumingMemoryBound(to:Int16.self)
  if count<n{underruns+=1}
  for i in 0..<n{if count>0{target[i]=ring[readIndex];readIndex=(readIndex+1)%ring.count;count-=1}else{target[i]=0}}
  b.pointee.mAudioDataByteSize=UInt32(n*2)
  let result=AudioQueueEnqueueBuffer(q,b,0,nil);if result != 0{callbackError=result}
  lock.unlock()
 }
 func setMuted(_ b:Bool){lock.lock();muted=b;if b{count=0;readIndex=writeIndex};lock.unlock()}
 func setFile(_ f:AVAudioFile?){lock.lock();file=f;lock.unlock()}
 func makeFile(_ url:URL)throws->AVAudioFile{try AVAudioFile(forWriting:url,settings:format.settings,commonFormat:.pcmFormatInt16,interleaved:true)}
 func report()->String{
  lock.lock();defer{lock.unlock()}
  let v=peak;peak=0
  let db=v>0 ? String(format:"%.0f dBFS",20*log10(Double(v)/32768)):"静音"
  return "\(db) · \(frames) 帧"+(callbackError==0 ? "":" · 错误 \(callbackError)")
 }
 func stop(){
  lock.lock();active=false;file=nil;lock.unlock()
  if let q=input{AudioQueueStop(q,true);AudioQueueDispose(q,true);input=nil}
  if let q=output{AudioQueueStop(q,true);AudioQueueDispose(q,true);output=nil}
 }
 deinit{stop()}
}
