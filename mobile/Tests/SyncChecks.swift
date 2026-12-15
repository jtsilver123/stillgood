import Foundation
@main struct CheckMarkers{
 static func main(){
  var b=MarkerBucket()
  let old=Data(repeating:0,count:16)
  precondition(b.add(old))
  precondition(!b.add(old))
  precondition(!b.add(Data([1,2])))
  for i in 1...MarkerBucket.limit{
   var n=UInt64(i).bigEndian
   var d=Data(bytes:&n,count:8)
   d.append(d)
   precondition(b.add(d))
  }
  precondition(!b.contains(old))
  precondition(MarkerBucket(b.data).ordered==b.ordered)
  precondition(MarkerBucket(Data([0])).ordered.isEmpty)
  print("Marker round trip, duplicates, eviction and invalid data passed")
 }
}
