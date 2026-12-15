const fs=require('node:fs'), assert=require('node:assert/strict'), vm=require('node:vm')
const nodes={},messages=[]
const env={assert,messages,setTimeout,clearTimeout,window:{webkit:{messageHandlers:{photos:{postMessage(m){messages.push(m)}}}}},document:{body:{},addEventListener(){},getElementById(id){return nodes[id]??={setAttribute(){},removeAttribute(){}}},querySelectorAll(){return []}}}
vm.createContext(env)
const page=fs.readFileSync('index.html','utf8')
const source=page.split('<script>')[1].split('</script>')[0]
vm.runInContext(source.slice(0,source.lastIndexOf('browse()')),env)
vm.runInContext(`
A=[{u:"a"},{u:"b"},{u:"c"},{u:"d"}]
const left={items:[0,1]},right={items:[2,3]}
queues={exact:[left,right],similar:[],clutter:[]}
D={};tab="scan"
showProgressSettings({enabled:true,grid:true,status:"Ready",marked:["a","b","c"]})
assert(remoteGroup(left));assert(!remoteGroup(right));assert(preferGrid)
overview.status="new";assert.deepEqual(gridItems(),[right])
overview.status="remote";assert.deepEqual(gridItems(),[left])
assert.equal(Object.keys(D).length,0)
D.a="later";assert(!remoteGroup(left))
showProgressSettings({enabled:false,grid:true,status:"Off",marked:["a","b","c"]})
assert(!remoteGroup(left));assert(!preferGrid);assert.equal(D.a,"later")
assert.equal(messages.length,0)
`,env)
console.log('Review markers, guest isolation from sync, grid filtering and no automatic choices passed')
vm.runInContext(`
{
 const pair={type:'exact',kind:'file',items:[0,1]}
 A=['a','b'].map((u,i)=>({u,cat:i?'Check subject':'Scenes',w:4000,h:3000,friends:[],motion:true}))
 refs=[pair,pair];running=false;D={};checked=new Set(['a','b']);verified=new Set(['a','b'])
 assert.equal(planFor(pair,0).actions.get(1),'mark')
 assert(autoReason(pair))
 A[0].motion=false
 assert.equal(planFor(pair,0).actions.get(1),'keep')
 A[0].motion=true;A[1].fav=true
 assert.equal(planFor(pair,0).actions.get(1),'keep')
 A[1].fav=false;pair.kind='visual'
 assert.equal(planFor(pair,0).actions.get(1),'keep')
}
`,env)
console.log('Exact still check, Live survivor, favorite and hold safeguards passed')
vm.runInContext(`
running=false;pending=false;report=null
el('query').focus=()=>{}
el('query').value='November'
el('from').value='2026-11-01'
el('to').value='2026-11-30'
const priorChoices=JSON.stringify(D)
search()
assert.equal(el('clearSearch').hidden,false)
clearSearch()
for(const id of ['query','from','to'])assert.equal(el(id).value,'')
assert.equal(el('clearSearch').hidden,true)
assert.equal(JSON.stringify(D),priorChoices)
`,env)
console.log('Clearing search resets dates and preserves decisions')
