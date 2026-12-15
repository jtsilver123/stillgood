import Foundation

struct ReviewDefaults {
 let db:UserDefaults
 let prefix:String
 func string(forKey key:String)->String?{db.string(forKey:prefix+key)}
 func bool(forKey key:String)->Bool{db.bool(forKey:prefix+key)}
 func dictionary(forKey key:String)->[String:Any]?{db.dictionary(forKey:prefix+key)}
 func stringArray(forKey key:String)->[String]?{db.stringArray(forKey:prefix+key)}
 func set(_ value:Any?,forKey key:String){db.set(value,forKey:prefix+key)}
 func removeObject(forKey key:String){db.removeObject(forKey:prefix+key)}
}

// A new key after reset keeps any still-running older build from restoring a stale draft.
struct ReviewStore {
 let db:ReviewDefaults
 init(db:UserDefaults){self.db=ReviewDefaults(db:db,prefix:"")}
 init(db:ReviewDefaults){self.db=db}
 static let scopes=["My Library"]
 static let epoch="review.generation"
 var generation:String { db.string(forKey:Self.epoch) ?? "" }
 var resume:Bool { db.bool(forKey:"review.autoResume") }
 func key(_ scope:String)->String {generation.isEmpty ? "plan3."+scope:"plan4."+generation+"."+scope}
 func metadata(_ item:String)->String {generation.isEmpty ? "review."+item:"review."+generation+"."+item}
 func legacy(_ scope:String)->[String:String]{
  guard generation.isEmpty else{return [:]}
  return db.dictionary(forKey:"v2."+scope) as? [String:String] ?? db.dictionary(forKey:"v1."+scope) as? [String:String] ?? [:]
 }
 func reset(){
  let keys=Self.scopes.flatMap{["v1."+$0,"v2."+$0,"plan3."+$0,key($0)]}
     + [metadata("search"),metadata("position"),"review.search","review.position"]
  db.set(UUID().uuidString,forKey:Self.epoch)
  db.set(false,forKey:"review.autoResume")
  for k in Set(keys){db.removeObject(forKey:k)}
 }
}
