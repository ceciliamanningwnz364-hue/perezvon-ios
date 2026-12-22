import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

typealias Obj = [String:Any]
extension Dictionary where Key == String, Value == Any {
 func str(_ k:String)->String { self[k] as? String ?? "" }
 func num(_ k:String)->Int { self[k] as? Int ?? 0 }
 func flag(_ k:String)->Bool { self[k] as? Bool ?? false }
 func obj(_ k:String)->Obj { self[k] as? Obj ?? [:] }
 func list(_ k:String)->[Obj] { self[k] as? [Obj] ?? [] }
}
struct Failure: LocalizedError {
 let reason:String
 init(_ s:String){reason=s}
 var errorDescription:String? {reason}
}
enum Core {
 static func start() throws {
  let home = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
  var url=home,values=URLResourceValues()
  values.isExcludedFromBackup=true
  try? url.setResourceValues(values)
  if let error=NevaStart(Bundle.main.resourcePath!,home.path) {
   defer { free(error) }
   throw Failure(String(cString:error))
  }
 }
 static func data(_ path:String,_ id:String="",_ payload:Data?=nil)throws->Data{
  let b=payload ?? Data()
  var count:Int32=0
  guard let p=b.withUnsafeBytes({ (raw: UnsafeRawBufferPointer) in
   NevaRequest(payload == nil ? "GET":"POST",path,id,raw.baseAddress,Int32(b.count),&count)
  }) else {throw Failure("Нет ответа от ядра НЕВЫ.")}
  defer{free(p)}
  if count<0{throw Failure(String(cString:p.assumingMemoryBound(to:CChar.self)))}
  return Data(bytes:p,count:Int(count))
 }
 static func json(_ data:Data)throws->Obj{
  try JSONSerialization.jsonObject(with:data,options:.fragmentsAllowed) as? Obj ?? [:]
 }
 static func state()throws->Obj {try json(data("/state"))}
 @discardableResult static func action(_ name:String,_ params:Obj=[:])throws->Obj{
  var args=params;args["Action"]=name
  return try json(data("/action","",JSONSerialization.data(withJSONObject:args)))
 }
 static func audio(_ ids:[String])throws->Data{
  var pcm=Data()
  for id in ids where !id.isEmpty {
   if !pcm.isEmpty {pcm.append(Data(count:1920))}
   pcm.append(try data("/audio",id))
  }
  var wav=Data("RIFF".utf8)
  func add(_ n:Int,_ len:Int=4){for i in 0..<len{wav.append(UInt8(truncatingIfNeeded:n >> (8*i)))}}
  add(pcm.count+36);wav.append(Data("WAVEfmt ".utf8));add(16);add(1,2);add(1,2);add(8000);add(16000);add(2,2);add(16,2);wav.append(Data("data".utf8));add(pcm.count);wav.append(pcm)
  return wav
 }
 static func readAudio(_ url:URL,rate:Double,limit:Double)throws->Data{
  let f=try AVAudioFile(forReading:url)
  let src=f.processingFormat
  let duration=Double(f.length)/src.sampleRate
  guard duration>=0.25,duration<=limit,let dst=AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:rate,channels:1,interleaved:false),let converter=AVAudioConverter(from:src,to:dst),let buf=AVAudioPCMBuffer(pcmFormat:dst,frameCapacity:AVAudioFrameCount(duration*rate)+2048) else{throw Failure("Проверьте длину записи, до \(Int(limit)) секунд.")}
  var err:NSError?
  let result=converter.convert(to:buf,error:&err){n,status in
   guard let input=AVAudioPCMBuffer(pcmFormat:src,frameCapacity:min(n,16384)),(try? f.read(into:input)) != nil,input.frameLength>0 else{status.pointee = .endOfStream;return nil}
   status.pointee = .haveData;return input
  }
  guard result != .error,let ch=buf.int16ChannelData else{throw Failure("Не удалось прочитать аудиофайл.")}
  return Data(bytes:ch[0],count:Int(buf.frameLength)*2)
 }
}
struct ShareItem:Identifiable { let id=UUID();let url:URL }
struct ShareView:UIViewControllerRepresentable{
 let item:ShareItem
 func makeUIViewController(context:Context)->UIActivityViewController{
  let c=UIActivityViewController(activityItems:[item.url],applicationActivities:nil)
  c.completionWithItemsHandler={_,_,_,_ in try? FileManager.default.removeItem(at:item.url)}
  return c
 }
 func updateUIViewController(_ c:UIActivityViewController,context:Context){}
}
final class Work:ObservableObject{
 @Published var snapshot:Obj=[:]
 @Published var busy=false
 @Published var note=""
 @Published var share:ShareItem?
 @Published var activity:Obj=[:]
 @Published var showCall=false
 @Published var login=""
 @Published var password=""
 @Published var server=""
 @Published var prefix="7"
 @Published var port="5060"
 @Published var number=""
 @Published var timeout=30
 @Published var tab=0
 @Published var recording=false
 var player:AVAudioPlayer?
 var recorder:AVAudioRecorder?
 let queue=DispatchQueue(label:"app.neva.work",qos:.userInitiated)
 var people:[Obj]{snapshot.list("People")}
 var steps:[Obj]{snapshot.list("Steps")}
 var leads:[Obj]{people.filter{$0.str("Status")=="Нужен звонок"}}
 func label(_ id:String)->String {steps.first{$0.str("ID")==id}?.str("Title") ?? id}
 func perform(_ job:@escaping ()throws->Obj,then:@escaping(Obj)->Void={_ in}){
  guard !busy else{return}
  busy=true
  queue.async{
   do{
    let res=try job()
    let state=try Core.state()
    DispatchQueue.main.async{self.snapshot=state;self.busy=false;then(res)}
   }catch{DispatchQueue.main.async{self.busy=false;self.note=error.localizedDescription}}
  }
 }
 func start(){
  perform({try Core.start();return [:]}){_ in self.waitModel()}
 }
 func waitModel(){
  if snapshot.str("Model")=="Загрузка" || [0,1].contains(snapshot.num("Brain")){
   DispatchQueue.main.asyncAfter(deadline:.now()+1){
    if self.busy || self.showCall{self.waitModel();return}
    self.perform({[:]}){_ in self.waitModel()}
   }
  }
 }
 func save(_ name:String,_ args:Obj=[:],message:String=""){
  perform({try Core.action(name,args)}){_ in self.note=message}
 }
 func listen(_ data:Data){
  do{
   try AVAudioSession.sharedInstance().setCategory(.playback)
   player=try AVAudioPlayer(data:data);player?.enableRate=true
   player?.rate=Float(snapshot.obj("Settings").num("Speed"))/100
   player?.play()
  }catch{note=error.localizedDescription}
 }
 func play(_ id:String){perform({["sound":try Core.audio([id])]}){r in if let d=r["sound"] as? Data{self.listen(d)}}}
 func export(_ path:String){
  perform({
   let u=FileManager.default.temporaryDirectory.appendingPathComponent("НЕВА-"+String(UUID().uuidString.prefix(6))+".xlsx")
   try Core.data("/"+path).write(to:u)
   return ["url":u]
  }){if let u=$0["url"] as? URL{self.share=ShareItem(url:u)}}
 }
 func dial(_ kind:String,_ args:Obj=[:]){
  var p=args;p["Config"]=["Login":login,"Password":password,"Server":server,"Port":Int(port) ?? 0,"Prefix":prefix,"Timeout":timeout] as Obj
  player?.stop()
  perform({try Core.action(kind,p)}){_ in
   self.showCall=true;self.activity=self.snapshot.obj("Activity");self.poll()
  }
 }
 func poll(){
  queue.asyncAfter(deadline:.now()+0.35){
   do{
    let info=try Core.json(Core.data("/activity"))
    DispatchQueue.main.async{
     self.activity=info
     if info.flag("Active"){self.poll()}else{self.perform({[:]})}
    }
   }catch{DispatchQueue.main.async{self.note=error.localizedDescription;self.showCall=false}}
  }
 }
}
