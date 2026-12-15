import Foundation
@main struct ResetTests{
 static func main(){
  let name="test.Stillgood."+UUID().uuidString
  let db=UserDefaults(suiteName:name)!
  defer{db.removePersistentDomain(forName:name)}
  let account=ReviewDefaults(db:db,prefix:"test.")
  let other=ReviewDefaults(db:db,prefix:"second.")
  let signed=ReviewStore(db:account)
  account.set(["sample":"keep"],forKey:signed.key("My Library"))
  precondition(other.dictionary(forKey:signed.key("My Library"))==nil)
  precondition(db.dictionary(forKey:signed.key("My Library"))==nil)
  signed.reset()
  precondition(!signed.generation.isEmpty && ReviewStore(db:other).generation.isEmpty)
  let s=ReviewStore(db:db)
  for _ in 0..<2{
   let original=s.generation
   for scope in ReviewStore.scopes{
    for key in [s.key(scope),"v1."+scope,"v2."+scope,"plan3."+scope]{db.set(["id":"keep"],forKey:key)}
    db.set(["id":"keep"],forKey:"applied."+scope)
   }
   db.set(["Test person"],forKey:"stars");db.set(["x"],forKey:"removed.ids")
   db.set(true,forKey:"review.autoResume")
   let keys=[s.metadata("search"),s.metadata("position")]
   for key in keys{db.set(["id":"value"],forKey:key)}
   s.reset()
   precondition(original != s.generation && !s.resume)
   for scope in ReviewStore.scopes{
    precondition(db.object(forKey:s.key(scope))==nil && s.legacy(scope).isEmpty)
    precondition(db.dictionary(forKey:"applied."+scope) != nil)
   }
   for k in keys{precondition(db.object(forKey:k)==nil)}
   precondition(db.stringArray(forKey:"stars")==["Test person"] && db.stringArray(forKey:"removed.ids")==["x"])
   db.set(["old":"later"],forKey:"plan3.My Library")
   precondition(db.object(forKey:s.key("My Library"))==nil)
  }
  print("Global reset, legacy migration, protections and repeat reset passed in isolated preferences")
 }
}
