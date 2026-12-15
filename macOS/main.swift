import PhotosUI
import CryptoKit
import Cocoa
import WebKit
import Photos
let names:[String]=[]
func json(_ v:Any)->String {String(data:try! JSONSerialization.data(withJSONObject:v,options:[.fragmentsAllowed]),encoding:.utf8)!}
final class ClipActions:NSObject{
 var block:((NSButton)->Void)?
 @objc func handle(_ sender:NSButton){block?(sender)}
}
class App:NSObject,NSApplicationDelegate,WKScriptMessageHandler,WKNavigationDelegate {
 #if STILLGOOD_APPLE
 let session=AppleSession()
 var markers:MarkerBridge?
 #endif
 var defaults=ReviewDefaults(db:.standard,prefix:"")
 var reviews:ReviewStore{ReviewStore(db:defaults)}
 var generationAtOpen=""
 var window:NSWindow!
 var web:WKWebView!
 var trip="My Library"
 var allowed=Set<String>()
 var decisions=[String:String]()
 var baseline=[String:String]()
 var assets=[String:PHAsset]()
 var busy=false
 var removed:Set<String> {Set(defaults.stringArray(forKey:"removed.ids") ?? [])}
 var eligible=Set<String>()
 var checkedGroups=[[String]]()
 var scanDates=[String:Date]()
 var locked=Set<String>()
 var previous=Set<String>()
 var scanIDs=Set<String>()
 var groupFor=[String:Int]()
 var liveRequest:PHImageRequestID?
 func playClip(_ id:String){
  guard permission,allowed.contains(id),let asset=assets[id],asset.mediaSubtypes.contains(.photoLive),window.attachedSheet==nil else{return}
  let sheet=NSPanel(contentRect:NSRect(x:0,y:0,width:680,height:510),styleMask:[.titled],backing:.buffered,defer:false)
  sheet.title="Live Photo"
  let view=PHLivePhotoView(frame:NSRect(x:0,y:56,width:680,height:454))
  view.isMuted=true
  let replay=NSButton(title:"Replay",target:nil,action:nil)
  let sound=NSButton(title:"Unmute",target:nil,action:nil)
  let done=NSButton(title:"Done",target:nil,action:nil)
  let label=NSTextField(labelWithString:"Loading motion…")
  let controls=NSStackView(views:[replay,sound,label,done])
  controls.frame=NSRect(x:18,y:8,width:644,height:40)
  controls.spacing=12
  sheet.contentView?.addSubview(view);sheet.contentView?.addSubview(controls)
  replay.isEnabled=false;sound.isEnabled=false
  done.keyEquivalent="\u{1b}";replay.keyEquivalent=" "
  let manager=PHImageManager.default()
  let actions=ClipActions()
  actions.block={ [weak self,weak sheet] sender in
   guard let self=self,let sheet=sheet else{return}
   if sender===done{self.window.endSheet(sheet)}
   else if sender===sound{view.isMuted.toggle();sound.title=view.isMuted ? "Unmute":"Mute";view.startPlayback(with:.full)}
   else{view.startPlayback(with:.full)}
  }
  for b in [replay,sound,done]{b.target=actions;b.action=#selector(ClipActions.handle(_:))}
  window.beginSheet(sheet){ [weak self] _ in
   view.stopPlayback();view.livePhoto=nil;actions.block=nil
   if let req=self?.liveRequest{manager.cancelImageRequest(req)}
   self?.liveRequest=nil
  }
  let opts=PHLivePhotoRequestOptions();opts.deliveryMode = .highQualityFormat;opts.isNetworkAccessAllowed=true
  liveRequest=manager.requestLivePhoto(for:asset,targetSize:CGSize(width:1350,height:920),contentMode:.aspectFit,options:opts){[weak sheet,weak self] live,info in
   if info?[PHImageResultIsDegradedKey] as? Bool==true{return}
   DispatchQueue.main.async{
    guard let sheet=sheet,self?.window.attachedSheet===sheet else{return}
    guard let live=live else{label.stringValue="Motion unavailable. Keep both if unsure.";return}
    view.livePhoto=live;label.stringValue="Space to replay · Esc to close";replay.isEnabled=true;sound.isEnabled=true
    view.startPlayback(with:.full)
   }
  }
 }


 func draft(_ key:String)->[String:String]{
  reviews.legacy(key)
 }
 func resetReviews(){
  guard !busy else{status("Stop the current scan before resetting.");return}
  let count=ReviewStore.scopes.reduce(0){$0+plan($1).count}
  let alert=NSAlert()
  alert.alertStyle = .warning
  alert.messageText="Reset all scans?"
  alert.informativeText="Clear all \(count) saved choices across every trip, date search and All Photos? This also clears your last search, review position, checked boxes and undo history. Automatic resume will turn off.\n\nYour photos, albums, starred people and scan cache stay intact. You can’t undo this reset."
  #if STILLGOOD_APPLE
  if markers?.sync.enabled==true {alert.informativeText+=" Sync is on. This clears synced review markers on your devices too."}
  #endif
  alert.addButton(withTitle:"Cancel")
  alert.addButton(withTitle:"Reset all scans").hasDestructiveAction=true
  guard alert.runModal() == .alertSecondButtonReturn else{return}
  #if STILLGOOD_APPLE
  markers?.reset()
  #endif
  reviews.reset();generationAtOpen=reviews.generation
  decisions.removeAll();baseline.removeAll();scanIDs.removeAll();checkedGroups.removeAll()
  locked.removeAll();previous.removeAll();eligible.removeAll();scanDates.removeAll()
  subset.removeAll();allowed.removeAll();assets.removeAll();trip=allName
  sharpen([],priority:[],cloud:false,zoom:false)
  web.evaluateJavaScript("resetDone()")
 }

 func plan(_ key:String)->[String:String]{
  var value=draft(key).filter{$0.value=="keep" || $0.value=="favorite" || $0.value=="later"}
  let newer=defaults.dictionary(forKey:reviews.key(key)) as? [String:String] ?? [:]
  value.merge(newer){_,new in new}
  return value
 }
 func storeDraft(){
  var all=defaults.dictionary(forKey:reviews.key(trip)) as? [String:String] ?? [:]
  for id in allowed where baseline[id] != decisions[id]{all[id]=decisions[id]}
  baseline=decisions
  defaults.set(all,forKey:reviews.key(trip))
 }
 func refresh(){
  assets.removeAll()
  let opt=PHFetchOptions();opt.includeAssetSourceTypes=[.typeUserLibrary];opt.includeHiddenAssets=false
  let data=PHAsset.fetchAssets(with:.image,options:opt)
  data.enumerateObjects{a,_,_ in
   let key=String(a.localIdentifier.prefix(36)).uppercased()
   if self.allowed.contains(key) {self.assets[key]=a}
  }
 }
 var permission:Bool {let p=PHPhotoLibrary.authorizationStatus(for:.readWrite);return p == .authorized || p == .limited}

 func applicationDidFinishLaunching(_ note:Notification){
  let cfg=WKWebViewConfiguration()
  cfg.userContentController.add(self,name:"photos")
  web=WKWebView(frame:.zero,configuration:cfg);web.navigationDelegate=self
  window=NSWindow(contentRect:NSRect(x:0,y:0,width:1170,height:795),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
  window.title="Stillgood · 5.4";window.minSize=NSSize(width:880,height:640);window.contentView=web;window.center();window.makeKeyAndOrderFront(nil)
  let bar=NSMenu();let item=bar.addItem(withTitle:"Stillgood",action:nil,keyEquivalent:"");let m=NSMenu();item.submenu=m;m.addItem(withTitle:"Quit Stillgood",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");NSApp.mainMenu=bar
  NSApp.activate(ignoringOtherApps:true)
  #if STILLGOOD_APPLE
  session.present(in:self)
  #else
  openLibrary()
  #endif
 }
 func openLibrary(){
  generationAtOpen=reviews.generation
  window.contentView=web
  web.loadHTMLString(try! String(contentsOf:Bundle.main.resourceURL!.appendingPathComponent("index.html"),encoding:.utf8),baseURL:nil)
 }
 func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
 func webView(_ webView:WKWebView,decidePolicyFor a:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){decisionHandler(a.request.url?.absoluteString=="about:blank" ? .allow:.cancel)}
 func status(_ s:String){web.evaluateJavaScript("statusText("+json(s)+")")}
 func connection(){
  previous.removeAll()
  for key in names+[allName]{
   for (id,d) in draft(key) where d=="keep" || d=="favorite" {previous.insert(id)}
   if key != trip {for (id,d) in plan(key) where d != "mark" {previous.insert(id)}}
   if let used=defaults.dictionary(forKey:"applied."+key) as? [String:String]{previous.formUnion(used.filter{$0.value=="keep"}.keys)}
  }
  web.evaluateJavaScript("elsewhere=new Set("+json(Array(previous.intersection(allowed)))+");stars="+json(defaults.stringArray(forKey:"stars") ?? [])+";void 0")
  web.evaluateJavaScript("connected("+json(assets.values.filter{$0.isFavorite}.map{String($0.localIdentifier.prefix(36)).uppercased()})+","+json(Array(assets.keys))+","+json(permission)+")")
  if !permission {status("Preview only · Connect to sync albums")}
  else {status("\(allowed.intersection(assets.keys).count) of \(allowed.count) matched in Photos")}
 }
 let allName="My Library"
 var catalog=[String:PHAsset]()
 var locationIndex=[String:[String:Any]]()
 var subset=Set<String>()
 var personalConfirmed=false
 func browse(){
  if !personalConfirmed {
   let prompt=NSAlert()
   prompt.messageText="Do you use iCloud Shared Library?"
   prompt.informativeText="This build cannot separate a Shared Library from personal photos. Only continue if you do not use Shared Library."
   prompt.addButton(withTitle:"Cancel")
   prompt.addButton(withTitle:"I don’t use Shared Library")
   guard prompt.runModal() == .alertSecondButtonReturn else {NSApp.terminate(nil);return}
   personalConfirmed=true
  }
  guard permission else{
   PHPhotoLibrary.requestAuthorization(for:.readWrite){p in DispatchQueue.main.async{
    if self.permission {self.browse()}else{self.web.evaluateJavaScript("cancelBrowse()");self.status("Allow Photos access to browse your library.")}
   }};return
  }
  web.evaluateJavaScript("lockUI()")
  DispatchQueue.global(qos:.userInitiated).async{
   let opt=PHFetchOptions();opt.includeAssetSourceTypes=[.typeUserLibrary];opt.includeHiddenAssets=false
   opt.sortDescriptors=[NSSortDescriptor(key:"creationDate",ascending:false)]
   let data=PHAsset.fetchAssets(with:.image,options:opt)
   var index=[String:[String:Any]]()
   var byID=[String:PHAsset](),metadata=[[String:Any]]()
   let deleted=self.removed
   data.enumerateObjects{a,_,_ in
    let id=String(a.localIdentifier.prefix(36)).uppercased()
    if deleted.contains(id){return}
    byID[id]=a
    var row:[String:Any]=["place":"Unknown place","places":[String](),"cat":"Check subject","friends":[String](),"bytes":0,"name":"Photo"]
    if let point=a.location?.coordinate {
     let labels=World.shared.names(point.latitude,point.longitude)
     var terms=row["places"] as? [String] ?? []
     for label in labels where !terms.contains(label) { terms.append(label) }
     row["places"]=terms
     if let name=labels.last,row["place"] as? String == "Unknown place" {row["place"]=name}
    }
    index[id]=row
    row["motion"]=a.mediaSubtypes.contains(.photoLive);row["burst"]=a.burstIdentifier != nil
    row["fav"]=a.isFavorite;row["w"]=a.pixelWidth;row["h"]=a.pixelHeight;row["u"]=id
    row["ts"]=Int(a.creationDate?.timeIntervalSince1970 ?? 0)
    if row["offset"]==nil {row["offset"]=TimeZone.current.secondsFromGMT(for:a.creationDate ?? Date())}
    metadata.append(row)
   }
   let query=json(self.reviews.resume ? self.defaults.dictionary(forKey:self.reviews.metadata("search")) ?? [:] : [:])
   let bookmark=json(self.reviews.resume ? self.defaults.dictionary(forKey:self.reviews.metadata("position")) ?? [:] : [:])
   let identity=json(self.defaults.string(forKey:"profile.me") ?? "")
   let script="catalogReady("+json(metadata)+","+query+","+bookmark+","+json(self.reviews.resume)+","+identity+")"
   DispatchQueue.main.async{
    self.catalog=byID;self.locationIndex=index
    self.web.evaluateJavaScript(script){_,error in if let error=error{self.status(error.localizedDescription);self.web.evaluateJavaScript("cancelBrowse()")}}
   }
  }
 }
 func openScope(_ ids:[String],_ label:String){
  let keys=Set(ids).intersection(catalog.keys).subtracting(removed)
  guard !keys.isEmpty else{web.evaluateJavaScript("cancelBrowse()");status("No accessible photos in this selection.");return}
  trip=names.contains(label) ? label:allName;subset=keys;allowed=keys;assets=catalog.filter{keys.contains($0.key)}
  checkedGroups=[];scanIDs=[];decisions=plan(trip).filter{keys.contains($0.key)};baseline=decisions
  web.evaluateJavaScript("removed=new Set("+json(Array(removed))+");beginScope("+json(decisions)+")"){_,error in
   if let error=error{self.status(error.localizedDescription);self.web.evaluateJavaScript("cancelBrowse()")}else{self.connection()}
  }
 }
 func connect(){
  busy=true;web.evaluateJavaScript("lockUI()")
  PHPhotoLibrary.requestAuthorization(for:.readWrite){s in
   DispatchQueue.main.async{
    self.busy=false;self.web.evaluateJavaScript("unlock()")
    guard s == .authorized || s == .limited else {self.status("Allow Photos access in System Settings → Privacy & Security → Photos.");return}
    self.refresh()
    self.connection()
   }
  }
 }
 func userContentController(_ c:WKUserContentController,didReceive m:WKScriptMessage){
  guard m.frameInfo.isMainFrame,let b=m.body as? [String:Any],let action=b["op"] as? String else{return}
  if generationAtOpen != reviews.generation {
   status("Scans were reset in another window. Reopen Stillgood to start fresh.");return
  }
  #if STILLGOOD_APPLE
  if action=="progressSettings" {markers?.handle(b);return}
  #endif
  if action=="identity",let name=b["name"] as? String,name.count<=256{defaults.set(name,forKey:"profile.me");return}
  if action=="play",let id=b["id"] as? String{playClip(id);return}
  if action=="groups",!busy,let sets=b["groups"] as? [[String]],b["trip"] as? String==trip{
   var map=[String:Int]()
   for (index,group) in sets.enumerated(){
    guard group.count>=2 else{return}
    for id in group{guard allowed.contains(id),map[id]==nil else{return};map[id]=index}
   }
   groupFor=map;return
  }
  if action=="resetReviews"{resetReviews();return}
  if action=="setResume",let on=b["on"] as? Bool{
   defaults.set(on,forKey:"review.autoResume")
   if !on{for k in ["position","search"]{defaults.removeObject(forKey:reviews.metadata(k))}}
   return
  }
  if action=="preview",b["trip"] as? String == trip,let ids=b["ids"] as? [String]{let zoom=b["zoom"] as? Bool ?? false;sharpen(ids,priority:Set((b["large"] as? [String] ?? []).prefix(2)),cloud:zoom && ids.count==1 && b["cloud"] as? Bool == true,zoom:zoom);return}
  if action=="bookmark",reviews.resume,let data=b["position"] as? [String:String]{defaults.set(data,forKey:reviews.metadata("position"));return}
  if action=="remember",reviews.resume,let data=b["search"] as? [String:String]{defaults.set(data,forKey:reviews.metadata("search"));return}
  if action=="cancelScan" {previewProgress?.cancel();sizePass?.cancel();scanJob?.cancel();return}
  if action=="stars",let stars=b["stars"] as? [String]{defaults.set(stars,forKey:"stars");return}
  if action=="save",b["trip"] as? String == trip,let d=b["d"] as? [String:String],d.allSatisfy({allowed.contains($0.key) && ["keep","mark","favorite","later"].contains($0.value)}) {
   #if STILLGOOD_APPLE
   let reviewed=Set(d.compactMap{key,value in value != "later" && decisions[key] != value ? key:nil})
   markers?.reviewed(reviewed)
   #endif
   decisions=d;storeDraft();web.evaluateJavaScript("saved()");return
  }
  if busy {status("Please wait for Photos to finish.");return}
  if action=="browse"{browse();return}
  if action=="subset",let ids=b["ids"] as? [String]{openScope(ids,b["label"] as? String ?? allName);return}
  if action=="scan",b["trip"] as? String==trip,let ids=b["ids"] as? [String],Set(ids)==allowed,!ids.isEmpty {eligible=Set(ids);scan();return}
  if action=="connect"{connect();return}
  guard b["trip"] as? String == trip,let d=b["d"] as? [String:String],d.allSatisfy({allowed.contains($0.key) && ["keep","mark","favorite","later"].contains($0.value)}) else{return}
  decisions=d;storeDraft()
  if action=="apply",let ids=b["ids"] as? [String],Set(ids).isSubset(of:allowed),!ids.isEmpty {eligible=Set(ids);apply()}
  if action=="heart",let id=b["id"] as? String,allowed.contains(id){heart(id)}
  if action=="removeSelected",let ids=b["ids"] as? [String]{removeSelected(ids,b["retain"] as? [String:String] ?? [:])}
 }
 func simple(_ a:PHAsset)->Bool{
  let r=PHAssetResource.assetResources(for:a)
  return ResourceSafety.unedited(a,r) && !a.isHidden && a.sourceType == .typeUserLibrary
 }
 func removeSelected(_ ids:[String],_ retain:[String:String]){
  let chosen=Set(ids)
  guard permission,!chosen.isEmpty,chosen.count==ids.count,chosen.isSubset(of:scanIDs),chosen.isSubset(of:allowed),
        chosen.isDisjoint(with:locked),chosen.isDisjoint(with:previous),
        ids.allSatisfy({decisions[$0]=="mark"}) else {status("The selection changed. Review it again.");return}
  refresh()
  let stars=Set(defaults.stringArray(forKey:"stars") ?? [])
  func current(_ id:String)->Bool{
   guard let a=assets[id],let date=scanDates[id],date==a.modificationDate else{return false}
   return a.sourceType == .typeUserLibrary && !a.isHidden
  }
  func safe(_ id:String)->Bool{
   guard current(id),let a=assets[id],simple(a),!a.isFavorite,a.canPerform(.delete),
         checkedGroups.contains(where:{$0.contains(id)}),
         let row=locationIndex[id],
         let people=row["friends"] as? [String],stars.isDisjoint(with:people) else{return false}
   let originals=checkedGroups.first(where:{$0.contains(id)})
   guard originals != nil else{return false}
   if originals != nil || groupFor[id] != nil || a.mediaSubtypes.contains(.photoLive) {
    guard let survivor=retain[id],let group=groupFor[id],groupFor[survivor]==group,
      !chosen.contains(survivor),scanIDs.contains(survivor),current(survivor),
      ["keep","favorite"].contains(decisions[survivor] ?? ""),let other=assets[survivor] else{return false}
    if let originals {
     guard originals.contains(survivor),survivor != id,!locked.contains(survivor),simple(other) else{return false}
    }
    if a.mediaSubtypes.contains(.photoLive) && !other.mediaSubtypes.contains(.photoLive){return false}
   }
   return true
  }
  for g in checkedGroups where !chosen.isDisjoint(with:g) {
   guard g.contains(where:{!chosen.contains($0) && !locked.contains($0) && current($0) && decisions[$0] != "mark" && assets[$0].map(simple)==true}) else{status("Keep a verified, unedited copy in each exact group. Nothing deleted.");return}
  }
  let blocked=ids.filter{!safe($0)}
  if !blocked.isEmpty {
   web.evaluateJavaScript("protect("+json(blocked)+")")
   status("Some photos changed, have edits or are protected. Nothing deleted. Review your selection again.")
   return
  }
  let alert=NSAlert();alert.alertStyle = .critical
  alert.messageText="Delete \(ids.count) selected photos from Apple Photos?"
  alert.informativeText="Your selection can include unique originals. These photos will leave your library and albums on all devices using iCloud Photos and move to Recently Deleted. Stillgood cannot undo this."
  let clips=ids.filter{assets[$0]?.mediaSubtypes.contains(.photoLive)==true}.count
  if clips>0 {alert.informativeText+="\n\nIncludes \(clips) Live Photo(s). Their motion and audio will also be removed and may differ from the copies you keep."}
  alert.addButton(withTitle:"Cancel");alert.addButton(withTitle:"Delete \(ids.count) photos").hasDestructiveAction=true
  alert.buttons[1].keyEquivalent="d"
  alert.buttons[1].keyEquivalentModifierMask=[.command,.shift]
  alert.informativeText+="\n\nPress Return to cancel or Shift-Command-D to delete."
  guard alert.runModal() == .alertSecondButtonReturn else{return}
  refresh()
  guard generationAtOpen==reviews.generation,ids.allSatisfy(safe),checkedGroups.allSatisfy({g in chosen.isDisjoint(with:g) || g.contains(where:{!chosen.contains($0) && !locked.contains($0) && current($0) && decisions[$0] != "mark" && assets[$0].map(simple)==true})}) else{status("A photo changed. Nothing deleted.");return}
  let targets=ids.compactMap{assets[$0]}
  busy=true;web.evaluateJavaScript("lockUI()")
  PHPhotoLibrary.shared().performChanges({PHAssetChangeRequest.deleteAssets(targets as NSArray)}){ok,err in
   DispatchQueue.main.async{
    self.busy=false
    if ok{
     for id in ids{self.decisions.removeValue(forKey:id);self.catalog.removeValue(forKey:id)}
     self.storeDraft()
     for id in ids {
      self.allowed.remove(id);self.eligible.remove(id);self.scanIDs.remove(id)
      self.assets.removeValue(forKey:id);self.groupFor.removeValue(forKey:id)
      self.scanDates.removeValue(forKey:id);self.subset.remove(id)
     }
     self.web.evaluateJavaScript("didRemove("+json(ids)+")")
    }else{self.web.evaluateJavaScript("unlock()");self.status(err?.localizedDescription ?? "Deletion canceled.")}
   }
  }
 }
 var requests=[PHImageRequestID]()
 var generation=0
 let previews=NSCache<NSString,NSData>()
 func sharpen(_ ids:[String],priority:Set<String>,cloud:Bool,zoom:Bool){
  generation+=1
  let serial=generation
  let manager=PHImageManager.default()
  requests.forEach{manager.cancelImageRequest($0)};requests.removeAll()
  guard permission else{return}
  previews.totalCostLimit=60*1024*1024
  for id in ids.prefix(40) {
   guard allowed.contains(id),let a=assets[id] else{continue}
   let edge=zoom ? 3200 : (priority.contains(id) ? 2000 : 960)
   let key=(id+"-\(edge)-\(a.modificationDate?.timeIntervalSince1970 ?? 0)") as NSString
   func deliver(_ data:Data?,_ msg:String){
    guard serial==self.generation else{return}
    let src=data.map{"data:image/jpeg;base64,"+$0.base64EncodedString()} ?? ""
    self.web.evaluateJavaScript("sharper("+json(id)+","+json(src)+","+json(msg)+");void 0")
   }
   if let data=previews.object(forKey:key){deliver(data as Data,edge<2000 ? "Thumb":"HD");continue}
   let opts=PHImageRequestOptions();opts.version = .current;opts.deliveryMode = .highQualityFormat;opts.resizeMode = .fast;opts.isNetworkAccessAllowed=cloud || priority.contains(id)
   if !cloud {
    let preview=PHImageRequestOptions();preview.isNetworkAccessAllowed=false;preview.deliveryMode = .fastFormat
    let small=manager.requestImage(for:a,targetSize:CGSize(width:480,height:480),contentMode:.aspectFit,options:preview){im,_ in
     guard let cg=im?.cgImage(forProposedRect:nil,context:nil,hints:nil) else{return}
     DispatchQueue.global(qos:.userInitiated).async{
      let bytes=NSBitmapImageRep(cgImage:cg).representation(using:.jpeg,properties:[.compressionFactor:0.86])
      DispatchQueue.main.async{deliver(bytes,"Preview")}
     }
    }
    requests.append(small)
   }
   let req=manager.requestImage(for:a,targetSize:CGSize(width:edge,height:edge),contentMode:.aspectFit,options:opts){image,info in
    if info?[PHImageCancelledKey] as? Bool == true || info?[PHImageResultIsDegradedKey] as? Bool == true{return}
    guard let image=image,let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) else{
     let inCloud=info?[PHImageResultIsInCloudKey] as? Bool == true
     DispatchQueue.main.async{deliver(nil,inCloud ? "iCloud" : "Preview")};return
    }
    let span=max(cg.width,cg.height)
    guard span>=min(840,max(a.pixelWidth,a.pixelHeight)) else{DispatchQueue.main.async{deliver(nil,"Preview")};return}
    DispatchQueue.global(qos:.userInitiated).async{
     let jpeg=NSBitmapImageRep(cgImage:cg).representation(using:.jpeg,properties:[.compressionFactor:0.93])
     DispatchQueue.main.async{
      if let jpeg=jpeg{self.previews.setObject(jpeg as NSData,forKey:key,cost:jpeg.count)}
      deliver(jpeg,jpeg==nil ? "Preview":(edge<2000 ? "Thumb":"HD"))
     }
    }
   }
   requests.append(req)
  }
 }
 let printStore = PrintStore()
 var previewProgress:Progress?
 var sizePass:SizePass?
 var scanJob: DuplicateScan?
 // Small local previews support comparison without bundling any library data.
 static func previewSignature(_ asset:PHAsset)->[String:Any]? {
  let opt=PHImageRequestOptions()
  opt.isNetworkAccessAllowed=false
  opt.isSynchronous=true
  opt.resizeMode = .fast
  var output:[String:Any]?
  PHImageManager.default().requestImage(for:asset,targetSize:CGSize(width:100,height:100),contentMode:.aspectFit,options:opt){image,_ in
   guard let image=image, let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) else{return}
   var bytes=[UInt8](repeating:0,count:1024)
   let success=bytes.withUnsafeMutableBytes{ptr -> Bool in
    guard let ctx=CGContext(data:ptr.baseAddress,width:16,height:16,bitsPerComponent:8,bytesPerRow:64,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return false}
    ctx.interpolationQuality = .high
    ctx.draw(cg,in:CGRect(x:0,y:0,width:16,height:16))
    return true
   }
   guard success else{return}
   var rgb=Data(),lum=Data()
   var detail=0
   for i in 0..<256{
    let j=i*4
    rgb.append(contentsOf:bytes[j...j+2])
    let light=(Int(bytes[j])+2*Int(bytes[j+1])+Int(bytes[j+2]))/4
    if i%16>0{detail+=abs(light-Int(lum[i-1]))}
    lum.append(UInt8(light))
   }
   output=["lum":lum.base64EncodedString(),"sig":rgb.base64EncodedString(),"detail":Double(detail)/240,"ratio":Double(asset.pixelWidth)/Double(max(1,asset.pixelHeight))]
  }
  return output
 }
 func scan() {
  guard permission, !assets.isEmpty else {status("Connect to Photos first.");return}
  let ids=eligible.sorted()
  let progress=Progress(totalUnitCount:Int64(ids.count));previewProgress=progress
  busy=true;groupFor.removeAll();checkedGroups=[];scanDates.removeAll();scanIDs=eligible
  web.evaluateJavaScript("scanning(true)")
  refresh()
  let current=assets
  let pass=SizePass();sizePass=pass
  pass.run(keys:ids,assets:current,progress:{count in
   DispatchQueue.main.async{self.web.evaluateJavaScript("sizeProgress(\(count))")}
  },done:{[self] sizes,complex,stopped in
   self.sizePass=nil
   if stopped {self.busy=false;self.web.evaluateJavaScript("scanStopped()");return}
   let job=DuplicateScan(store:printStore,keys:ids,cloud:true,
   revision:{DuplicateScan.version(current[$0])},
   reader:{id,network,reply in DuplicateScan.read(current[id],cloud:network,completion:reply)},
   progress:{tried,read,reused in
    DispatchQueue.main.async {
     self.web.evaluateJavaScript("scanProgress(\(tried),\(read),\(reused))")
    }
   },
   done:{result in
    var matches=[String:[String:Any]]()
    for (i,id) in ids.enumerated() {
     if result.stopped || progress.isCancelled {break}
     if i%100==0 {
      DispatchQueue.main.async {self.web.evaluateJavaScript("previewProgress(\(i),\(ids.count))")}
     }
     guard let asset=current[id] else{continue}
     if let value=autoreleasepool(invoking:{Self.previewSignature(asset)}){matches[id]=value}
    }
    let signatures=json(matches)
    DispatchQueue.main.async {
     self.busy=false;self.scanJob=nil;self.previewProgress=nil
     if result.stopped || progress.isCancelled {self.web.evaluateJavaScript("scanStopped()");return}
     self.checkedGroups=result.groups
     self.locked=Set(result.groups.flatMap{$0}.filter{!result.verified.contains($0)}).union(complex)
     var checked=[String]()
     for id in result.completed {
      guard let a=current[id],let date=a.modificationDate else {continue}
      self.scanDates[id]=date;checked.append(id)
     }
     self.web.evaluateJavaScript("mergeSignatures("+signatures+");duplicates("+json(result.dictionary)+","+json(checked)+","+json(Array(self.locked.union(complex)))+")")
    }
   })
  job.sizes=sizes;scanJob=job;job.start()
  })
 }
 func heart(_ id:String){
  guard permission,let a=assets[id],a.canPerform(.properties) else{status("Connect to Photos to favorite this photo.");return}
  if a.isFavorite {status("Already a favorite in Photos.");return}
  let msg=NSAlert();msg.messageText="Mark as a favorite in Apple Photos?"
  msg.informativeText="This updates your library now. Album choices stay separate."
  msg.addButton(withTitle:"Favorite");msg.addButton(withTitle:"Cancel")
  guard msg.runModal() == .alertFirstButtonReturn else{return}
  do {try PHPhotoLibrary.shared().performChangesAndWait{PHAssetChangeRequest(for:a).isFavorite=true}
   refresh();connection();status("Added to Photos favorites.")
  } catch{status(error.localizedDescription)}
 }
 func apply(){
  guard permission else{status("Connect to Photos before updating the album.");return}
  refresh()
  let key="album."+trip+"keep",title=trip+" · Keep"
  let id=defaults.string(forKey:key)
  let album=id.flatMap{PHAssetCollection.fetchAssetCollections(withLocalIdentifiers:[$0],options:nil).firstObject}
  if id != nil && (album?.localizedTitle != title || album?.assetCollectionSubtype != .albumRegular) {status("The linked album was renamed or removed. Restore it before syncing.");return}
  var members=Set<String>()
  if let album=album {PHAsset.fetchAssets(in:album,options:nil).enumerateObjects{a,_,_ in members.insert(String(a.localIdentifier.prefix(36)).uppercased())}}
  let mapped=decisions.filter{eligible.contains($0.key) && ($0.value=="keep" || $0.value=="favorite")}
  var prior=defaults.dictionary(forKey:"applied."+trip) as? [String:String] ?? [:]
  let add=mapped.filter{$0.value != "pass" && !members.contains($0.key)}.keys.compactMap{assets[$0]}
  let drop=mapped.filter{$0.value=="pass" && prior[$0.key]=="keep" && members.contains($0.key)}.keys.compactMap{assets[$0]}
  let missing=mapped.keys.filter{assets[$0]==nil}.count
  if add.isEmpty && drop.isEmpty {status(missing>0 ? "No changes. \(missing) photos unavailable." : "Album up to date. No changes needed.");return}
  if let album=album,(!add.isEmpty && !album.canPerform(.addContent)) || (!drop.isEmpty && !album.canPerform(.removeContent)){status("This album cannot be edited.");return}
  let alert=NSAlert();alert.messageText="\(album==nil ? "Create":"Update") “\(title)” in Photos?"
  var lines=[String]()
  if !add.isEmpty{lines.append("Add \(add.count) photos.")}
  if !drop.isEmpty{lines.append("Remove \(drop.count) from this album only.")}
  if missing>0{lines.append("Skip \(missing) unavailable photos.")}
  alert.informativeText=lines.joined(separator:"\n")+"\n\nOnly reviewed photos in this selection are affected. Originals, favorites and other albums stay untouched. Sync through iCloud may follow."
  alert.addButton(withTitle:"Update album");alert.addButton(withTitle:"Cancel")
  guard alert.runModal() == .alertFirstButtonReturn else{return}
  var made:String?,failed=false
  do{
   try PHPhotoLibrary.shared().performChangesAndWait{
    let req:PHAssetCollectionChangeRequest
    if let album=album{guard let r=PHAssetCollectionChangeRequest(for:album) else{failed=true;return};req=r}
    else{req=PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle:title);made=req.placeholderForCreatedAssetCollection.localIdentifier}
    if !add.isEmpty{req.addAssets(add as NSArray)}
    if !drop.isEmpty{req.removeAssets(drop as NSArray)}
   }
   if failed{status("Album update unavailable. No changes made.");return}
   if let made=made{defaults.set(made,forKey:key)}
   for a in add{prior[String(a.localIdentifier.prefix(36)).uppercased()]="keep"}
   for a in drop{prior.removeValue(forKey:String(a.localIdentifier.prefix(36)).uppercased())}
   defaults.set(prior,forKey:"applied."+trip)
   web.evaluateJavaScript("synced()");status("Updated “"+title+"” in Photos.")
  }catch{status(error.localizedDescription)}
 }
}
let app=NSApplication.shared;let delegate=App();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
