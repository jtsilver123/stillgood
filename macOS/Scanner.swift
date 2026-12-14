import Foundation
import Photos
import CryptoKit

// Never store original files. Entries are reusable only for the same asset version.
struct PrintEntry: Codable {
    let revision: String
    let digest: String
    var length: Int? = nil
}
final class PrintStore {
    let url: URL
    var values = [String: PrintEntry]()
    var loaded = false
    var fresh = Set<String>()
    init(url: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Stillgood/prints-v1.json")) { self.url = url }
    func load() {
        guard !loaded else {return}
        loaded = true
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([String: PrintEntry].self, from: data) { values = saved }
    }
    func lookup(_ key: String, _ revision: String?) -> String? {
        guard let rev = revision, let item = values[key], item.revision == rev,
              Data(base64Encoded: item.digest)?.count == 32 else {return nil}
        return item.digest
    }
    func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(values).write(to: url, options: .atomic)
        } catch { /* In-memory reuse still works when disk storage is unavailable. */ }
    }
}
struct ScanSummary {
    let groups: [[String]]
    let verified: Set<String>
    let completed: Set<String>
    let checked, reused, tried, unique: Int
    let stopped, cloud: Bool
    var dictionary: [String: Any] {
        ["unique":unique,"groups": groups, "read": checked, "reused": reused, "attempted": tried, "stopped": stopped, "cloud": cloud]
    }
}
final class DigestStream {
    private let lock = NSLock()
    private var sha = SHA256()
    private(set) var bytes = 0
    func add(_ data: Data) {
        lock.lock(); defer {lock.unlock()}
        bytes += data.count
        sha.update(data:data)
    }
    func finish(_ error: Error?) -> String? {
        lock.lock(); defer {lock.unlock()}
        guard bytes > 0, error == nil else {return nil}
        return Data(sha.finalize()).base64EncodedString()
    }
}

// The serial queue owns all counters. PhotoKit streams at most four files at a time.
final class DuplicateScan {
    typealias Completion = (String?) -> Void
    typealias Reader = (String, Bool, @escaping Completion) -> (() -> Void)?
    let queue = DispatchQueue(label:"Stillgood.scan",qos:.userInitiated)
    let store: PrintStore
    let cloud: Bool
    let keys: [String]
    let revision: (String)->String?
    let reader: Reader
    let progress: (Int,Int,Int)->Void
    let done: (ScanSummary)->Void
    var sizes=[String:Int](), unique=Set<String>()
    var measured=false
    var pending = [String](), running = [String:()->Void]()
    var digests = [String:String](), verified = Set<String>()
    var attempted = 0, reused = 0, writes = 0
    var verifying = false, finished = false
    var lastUpdate = 0.0
    init(store: PrintStore, keys: [String], cloud: Bool, revision: @escaping (String)->String?,
         reader: @escaping Reader, progress: @escaping (Int,Int,Int)->Void, done: @escaping (ScanSummary)->Void) {
        self.store=store;self.keys=keys;self.cloud=cloud;self.revision=revision
        self.reader=reader;self.progress=progress;self.done=done
    }
    static func version(_ asset: PHAsset?) -> String? {
        guard let asset=asset, let modified=asset.modificationDate else {return nil}
        return [asset.localIdentifier,String(modified.timeIntervalSince1970.bitPattern),String(asset.pixelWidth),String(asset.pixelHeight)].joined(separator:"/")
    }
    static func read(_ asset: PHAsset?, cloud: Bool, completion: @escaping Completion) -> (() -> Void)? {
        guard let asset=asset,let original=PHAssetResource.assetResources(for:asset).first(where:{$0.type == .photo}) else {return nil}
        let options=PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed=cloud
        let stream=DigestStream(), manager=PHAssetResourceManager.default()
        let request=manager.requestData(for:original,options:options,dataReceivedHandler:stream.add) { error in
            completion(stream.finish(error).map{String(stream.bytes)+"|"+$0})
        }
        return {manager.cancelDataRequest(request)}
    }
    // Resolve missing sizes first. A failed read stays unchecked and never becomes a candidate for deletion.
    static func singletons(_ sizes:[String:Int]) -> Set<String> {
        var counts=[Int:Int]()
        for size in sizes.values where size>0 {counts[size,default:0]+=1}
        return Set(sizes.keys.filter{counts[sizes[$0]!] == 1})
    }
    func start() {
        queue.async {
            self.store.load()
            for key in self.keys {
                if let print=self.store.lookup(key,self.revision(key)), self.sizes[key] != nil || self.store.values[key]?.length != nil {
                    if self.sizes[key]==nil {self.sizes[key]=self.store.values[key]?.length}
                    self.digests[key]=print
                    if self.store.fresh.contains(key) {self.verified.insert(key)}
                } else if self.sizes[key]==nil {self.pending.append(key)}
            }
            self.reused=self.digests.count
            self.attempted=self.reused
            self.pump()
        }
    }
    func cancel() {
        queue.async {
            guard !self.finished else {return}
            for stop in self.running.values {stop()}
            self.running.removeAll()
            self.finish(true)
        }
    }
    func groups() -> [[String]] {
        Dictionary(grouping:digests.keys,by:{digests[$0]!}).values.filter{$0.count>1}.map{$0.sorted()}.sorted{$0[0]<$1[0]}
    }
    func receive(_ key:String, _ digest:String?) {
        queue.async {
            guard !self.finished, self.running.removeValue(forKey:key) != nil else {return}
            if !self.verifying {self.attempted+=1}
            if let payload=digest {
                let parts=payload.split(separator:"|")
                let digest=String(parts.last!)
                if parts.count==2,let length=Int(parts[0]) {self.sizes[key]=length}
                self.digests[key]=digest
                self.verified.insert(key)
                if let rev=self.revision(key) {
                    self.store.values[key]=PrintEntry(revision:rev,digest:digest,length:self.sizes[key])
                    self.store.fresh.insert(key)
                    self.writes+=1
                    if self.writes % 1000 == 0 {self.store.save()}
                }
            }
            self.pump()
        }
    }
    func pump() {
        while running.count < (cloud ? 5 : 4),let key=pending.popLast() {
            let stop=autoreleasepool { reader(key,cloud) { [weak self] digest in self?.receive(key,digest) } }
            if let stop=stop {running[key]=stop}
            else if !verifying {attempted+=1}
        }
        let now=ProcessInfo.processInfo.systemUptime
        if now-lastUpdate>0.2 {
            lastUpdate=now
            progress(attempted,digests.count+unique.count,reused)
        }
        guard pending.isEmpty && running.isEmpty else {return}
        if !measured {
            measured=true
            let singles=Self.singletons(sizes)
            for key in keys where digests[key]==nil && sizes[key] != nil {
                if singles.contains(key) {unique.insert(key);attempted+=1}
                else {pending.append(key)}
            }
            if !pending.isEmpty {pump();return}
        }
        if !verifying {
            // A result loaded from disk alone must never enable deleting a photo.
            verifying=true
            pending=groups().flatMap{$0}.filter{!verified.contains($0)}
            if !pending.isEmpty {pump();return}
        }
        finish(false)
    }
    func finish(_ stopped: Bool) {
        finished=true
        if writes>0 {store.save()}
        done(ScanSummary(groups:groups(),verified:verified,completed:Set(digests.keys).union(unique),checked:digests.count+unique.count,reused:reused,tried:attempted,unique:unique.count,stopped:stopped,cloud:cloud))
    }
}


enum ResourceSafety {
    static func eligible(_ types:[PHAssetResourceType], live:Bool, burst:Bool) -> Bool {
        if burst {return false}
        if live { return types.count==2 && types.contains(.photo) && types.contains(.pairedVideo) }
        return types == [.photo]
    }
    static func unedited(_ asset:PHAsset, _ resources:[PHAssetResource]) -> Bool {
        eligible(resources.map{$0.type}, live:asset.mediaSubtypes.contains(.photoLive),burst:asset.burstIdentifier != nil)
    }
}
struct ResourceStamp: Codable {
    let version:String
    let size:Int
    let protected:Bool
}
final class SizePass {
    private let lock=NSLock()
    private var stopped=false
    private var sizes=[String:Int](),complex=Set<String>()
    private var finished=0
    func cancel(){lock.lock();stopped=true;lock.unlock()}
    func run(keys:[String],assets:[String:PHAsset],progress:@escaping(Int)->Void,done:@escaping([String:Int],Set<String>,Bool)->Void){
        DispatchQueue.global(qos:.userInitiated).async{
            let cache=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("Stillgood/sizes-v2.json")
            let prior=(try? JSONDecoder().decode([String:ResourceStamp].self,from:Data(contentsOf:cache))) ?? [:]
            var saved=prior
            let lanes=4
            DispatchQueue.concurrentPerform(iterations:lanes) { lane in
                for start in stride(from:lane*96,to:keys.count,by:96*lanes) {
                    self.lock.lock();let cancel=self.stopped;self.lock.unlock()
                    if cancel {break}
                    let end=min(start+96,keys.count)
                    var part=[String:Int](),protected=Set<String>(),updates=[String:ResourceStamp]()
                    autoreleasepool {
                        for id in keys[start..<end] {
                            guard let asset=assets[id] else {continue}
                            let v=DuplicateScan.version(asset)
                            if let v=v,let old=prior[id],old.version==v,old.size>0 {
                                part[id]=old.size
                                if old.protected {protected.insert(id)}
                                continue
                            }
                            let list=PHAssetResource.assetResources(for:asset)
                            if !ResourceSafety.unedited(asset,list){protected.insert(id)}
                            if #available(macOS 27.0,*),let size=list.first(where:{$0.type == .photo})?.dataSize,size>0 {
                                part[id]=size
                                if let v=v {updates[id]=ResourceStamp(version:v,size:size,protected:protected.contains(id))}
                            }
                        }
                    }
                    self.lock.lock()
                    self.sizes.merge(part){_,v in v};self.complex.formUnion(protected)
                    saved.merge(updates){_,v in v}
                    self.finished+=end-start;progress(self.finished)
                    self.lock.unlock()
                }
            }
            try? FileManager.default.createDirectory(at:cache.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try? JSONEncoder().encode(saved).write(to:cache,options:.atomic)
            DispatchQueue.main.async{done(self.sizes,self.complex,self.stopped)}
        }
    }
}
