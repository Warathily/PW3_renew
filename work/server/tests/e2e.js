const test=require('node:test'), a=require('node:assert/strict')
const https=require('node:https'), fs=require('node:fs'), path=require('node:path')
const {once}=require('node:events'),{execFileSync}=require('node:child_process')
const {issue}=require('../scripts/pki'), create=require('../server')
test('simulated HTTP: pinned destination, mixed DNS, redirect and image bounds',()=>{
  execFileSync('python',['-B',path.join(__dirname,'content.py')])
})
test('PW3 mTLS',async t=>{
  const dir=fs.mkdtempSync(path.join(__dirname,'run-')),root=path.join(dir,'private')
  const agents={}
  let server,port
  t.after(async()=>{
    for(const agent of Object.values(agents))agent.destroy()
    server?.closeAllConnections()
    if(server?.listening)await new Promise(resolve=>server.close(resolve))
    if(path.dirname(dir)===__dirname && path.basename(dir).startsWith('run-'))
      fs.rmSync(dir,{recursive:true,maxRetries:3})
  })
  process.env.PW3_P12_PASSWORD=require('node:crypto').randomUUID()
  issue(root,'init')
  const read=f=>fs.readFileSync(path.join(root,f))
  const ca=read('ca.pem')
  agents.none=new https.Agent({ca})
  for(const [id,mode] of Object.entries({phone:'admin_phone',a:'kindle',b:'pending',old:'expired',unknown:'unregistered'})){
    issue(root,mode,id)
    const name='clients/'+id
    agents[id]=new https.Agent({ca,keepAlive:true,maxSockets:1,...(id==='phone'?
      {pfx:read(name+'.p12'),passphrase:process.env.PW3_P12_PASSWORD}:
      {key:read(name+'.key'),cert:read(name+'.pem')})})
  }
  delete process.env.PW3_P12_PASSWORD
  async function start(){
    server=create(root)
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    port=server.address().port
  }
  await start()
  const books='/api/books',admin='/api/admin/books',devices='/api/admin/devices'
  let socket
  async function call(who,url,data,status=200){
    const req=https.request({host:'127.0.0.1',port,agent:agents[who],path:url,
      method:data?'POST':'GET',headers:{'Content-Type':'application/json'}})
    req.setTimeout(10000,()=>req.destroy(Error('timeout')))
    req.end(JSON.stringify(data))
    const [r]=await once(req,'response')
    socket=r.socket
    const parts=[]
    for await(const part of r)parts.push(part)
    const body=Buffer.concat(parts)
    a.equal(r.statusCode,status,who+' '+url+' '+body.toString().slice(0,100))
    if(status===401||status===403)a.deepEqual(JSON.parse(body),{error:status===401?'unauthorized':'forbidden'})
    return r.headers['content-type'].startsWith('application/json')?JSON.parse(body):body
  }
  await t.test('no certificate 401 / unknown and pending 403 / expired 401',async()=>{
    for(const [who,status] of [['none',401],['unknown',403],['b',403],['old',401]])await call(who,books,null,status)
    await call('phone',devices,{id:'b',action:'approve'})
    a.deepEqual((await call('b',books)).books,[])
  })
  const image=execFileSync('python',['-B','-c',"from PIL import Image;import sys;Image.linear_gradient('L').resize((2144,200)).save(sys.stdout.buffer,'PNG')"]).toString('base64')
  const article={format:'html',body:'<title>Secret</title><article><p>one</p><script>x</script><p>two</p><p>three</p></article>',devices:['a'],client_dedup_key:'one',image}
  const first=await call('phone',admin,article,201)
  const url=books+'/'+first.id
  const second=await call('phone',admin,{format:'markdown',body:'# private\n**hidden**',devices:['b'],image},201)
  await t.test('P12 delivery, dedup, assignments, metadata and 16 gray levels',async()=>{
    a.deepEqual(await call('phone',admin,article),first)
    a.deepEqual(await call('phone',admin,{...article,client_dedup_key:'alias'}),first)
    a.deepEqual(await call('phone',admin,{...article,client_dedup_key:'alias',body:'different'}),first)
    const list=(await call('a',books)).books
    a.equal(list.length,1)
    a.equal(list[0].title,'Secret')
    a.deepEqual((await call('a',url)).paragraphs,['one','two','three'])
    a.deepEqual((await call('b',books+'/'+second.id)).paragraphs,['private','hidden'])
    execFileSync('python',['-B','-c',"from PIL import Image;import sys,io;i=Image.open(io.BytesIO(sys.stdin.buffer.read()));assert i.mode=='L' and i.size==(1072,100) and set(i.tobytes())==set(range(0,256,17))"],{input:await call('a',url+'/image')})
    await call('phone',admin+'/'+first.id,{devices:['a'],pinned:true,rank:2})
    a.equal((await call('phone',books)).books[0].id,first.id)
  })
  const pos={content_version:first.content_version,base_progress_version:0,paragraph_index:1,char_offset:1}
  await t.test('deny foreign text, image, progress and admin access',async()=>{
    for(const p of [books+'/'+second.id,books+'/'+second.id+'/image',devices,'/'])await call('a',p,null,403)
    await call('a',admin,article,403)
    await call('a',url+'/progress',{...pos,device:'b'},403)
  })
  await t.test('progress 0 -> 1, persistent conflict, phone resolves -> 2',async()=>{
    const p=url+'/progress'
    await call('a',p,{...pos,content_version:'stale'},409)
    a.equal((await call('a',p,pos)).progress_version,1)
    a.equal((await call('a',p,pos)).progress_version,1)
    const conflict=await call('a',p,{...pos,paragraph_index:2},409)
    a.equal(conflict.status,'conflict')
    a.equal(conflict.current.paragraph_index,1)
    a.equal(conflict.incoming.paragraph_index,2)
    await new Promise(resolve=>server.close(resolve))
    await start()
    a.deepEqual(await call('a',p,pos,409),conflict)
    const solved=await call('phone',url+'/resolve',{...pos,device:'a',base_progress_version:1,choice:'incoming'})
    a.deepEqual(solved,{status:'ok',progress_version:2,current:conflict.incoming})
  })
  await t.test('revoke closes reused socket immediately, reconnect 403, B unaffected',async()=>{
    await call('a',books)
    const live=socket
    await call('a',url)
    a.equal(socket,live)
    const closed=once(live,'close')
    await call('phone',devices,{id:'a',action:'revoke'})
    const timer=setTimeout(()=>live.destroy(Error('revocation timeout')),1000)
    await closed
    clearTimeout(timer)
    a.ok(live.destroyed)
    await call('a',books,null,403)
    await call('a',url+'/image',null,403)
    await call('b',books)
  })
  await t.test('plain text and SSRF rejection',async()=>{
    await call('phone',admin,{format:'text',body:'plain',devices:[]},201)
    for(const url of ['http://127.0.0.1/','http://169.254.169.254/','http://[::1]/','file:///'])
      await call('phone',admin,{format:'url',url,devices:[]},422)
  })
  await t.test('390px Chromium: deliver, assign, pin, fit viewport',async()=>{
    await require('node:util').promisify(require('node:child_process').execFile)(
      'python',['-B',path.join(__dirname,'mobile.py'),root,String(port)],
      {windowsHide:true,timeout:30000,env:{...process.env,TEMP:dir,TMP:dir}})
    a.equal((await call('b',books)).books[0].title,'雨天读书')
  })
})

