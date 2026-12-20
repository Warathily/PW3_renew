const https=require('node:https'), fs=require('node:fs'), path=require('node:path')
const {randomUUID}=require('node:crypto')
const {execFile}=require('node:child_process')
const {home}=require('./scripts/pki')
const open=require('./db')
const check=(ok,code=400,error='invalid')=>{if(!ok) throw {code,error}}
const deny=ok=>check(ok,403,'forbidden')
const integer=x=>Number.isSafeInteger(x)&&x>=0
const str=(x,n)=>typeof x==='string'&&x.length<=n
let jobs=0
async function processContent(data){
  check(jobs<2,503,'busy')
  jobs++
  try{
    return await new Promise((resolve,reject)=>{
      const child=execFile('python',['-B',path.join(__dirname,'process.py')],
        {timeout:15000,maxBuffer:32000000,windowsHide:true},(err,out)=>{
          try{resolve(JSON.parse(out))}catch{reject({code:422,error:'content'})}
        })
      child.stdin.on('error',()=>{})
      child.stdin.end(JSON.stringify(data))
    })
  }finally{jobs--}
}
async function read(req){
  check(req.headers['content-type']?.split(';')[0]==='application/json',415,'json_required')
  const chunks=[]
  let size=0
  for await(const chunk of req){
    size+=chunk.length
    check(size<=8000000,413,'large')
    chunks.push(chunk)
  }
  try{
    const data=JSON.parse(Buffer.concat(chunks))
    if(data && typeof data==='object'&&!Array.isArray(data))return data
  }catch{}
  check(false)
}
function create(root=home){
  const db=open(root)
  const get=(q,...args)=>db.prepare(q).get(...args)
  const run=(q,...args)=>db.prepare(q).run(...args)
  const all=(q,...args)=>db.prepare(q).all(...args)
  const sockets=new Map()
  function identify(socket){
    const cert=socket.getPeerX509Certificate()
    check(socket.authorized&&cert&&Date.parse(cert.validFrom)<=Date.now()&&Date.now()<Date.parse(cert.validTo),401,'unauthorized')
    const device=get('SELECT id,status,role FROM devices WHERE der=?',cert.raw)
    deny(device?.status==='approved'&&['admin_phone','kindle'].includes(device.role))
    return device
  }
  const approved=id=>str(id,32)&&get("SELECT 1 FROM devices WHERE id=? AND role='kindle' AND status='approved'",id)
  function assign(book,devices){
    check(Array.isArray(devices)&&devices.every(approved))
    for(const id of devices)run('INSERT OR IGNORE INTO shelf VALUES(?,?,?)',id,book,
      JSON.stringify({status:'ok',progress_version:0,current:{paragraph_index:0,char_offset:0}}))
    for(const {device} of all('SELECT device FROM shelf WHERE book=?',book))
      if(!devices.includes(device))run('DELETE FROM shelf WHERE book=? AND device=?',book,device)
  }
  function transaction(fn){
    db.exec('BEGIN IMMEDIATE')
    try{const result=fn();db.exec('COMMIT');return result}
    catch(e){db.exec('ROLLBACK');throw e}
  }
  const fields='id,title,author,url,format,content_version,pinned,rank,image IS NOT NULL AS has_image'
  const order=' ORDER BY pinned DESC,rank,id DESC'
  const asset=name=>fs.readFileSync(path.join(root,name))
  const server=https.createServer({
    ca:asset('ca.pem'),key:asset('server.key'),cert:asset('server.pem'),
    // Let HTTP return 401 for missing/invalid certificates. identify() always
    // checks OpenSSL's authorization result before reading data or routing.
    minVersion:'TLSv1.2',requestCert:true,rejectUnauthorized:false,
    requestTimeout:20000,headersTimeout:10000
  },async(req,res)=>{
    const socket=req.socket
    function send(data,status=200,type='application/json'){
      res.writeHead(status,{'Content-Type':type==='image/png'?type:type+'; charset=utf-8','Cache-Control':'no-store',
        'X-Content-Type-Options':'nosniff','Content-Security-Policy':"default-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"})
      res.end(Buffer.isBuffer(data)?data:JSON.stringify(data))
    }
    try{
      const me=identify(socket)
      const admin=me.role==='admin_phone'
      const p=req.url, post=req.method==='POST'
      deny(!req.headers.origin||req.headers.origin==='https://'+req.headers.host)
      deny(!req.headers['sec-fetch-site']||['same-origin','none'].includes(req.headers['sec-fetch-site']))
      check(post||req.method==='GET',405,'method')
      if(!p.startsWith('/api/')||p.startsWith('/api/admin/'))deny(admin)
      const d=post?await read(req):{}
      identify(socket)
      if(!post){
        const file=new Map([['/',['index.html','text/html']],['/app.js',['app.js','text/javascript']],['/style.css',['style.css','text/css']]]).get(p)
        if(file)return send(fs.readFileSync(path.join(__dirname,'public',file[0])),200,file[1])
        if(p==='/api/admin/devices')return send({self:me.id,devices:all('SELECT id,role,status,expires FROM devices')})
        if(p==='/api/books'){
          const books=admin?all('SELECT '+fields+' FROM books'+order):
            all('SELECT '+fields+' FROM books JOIN shelf ON book=id WHERE device=?'+order,me.id)
          for(const b of books){
            b.readers=all('SELECT device,progress FROM shelf WHERE book=?'+(admin?'':' AND device=?'),b.id,...admin?[]:[me.id])
              .map(r=>({device:r.device,...JSON.parse(r.progress)}))
          }
          return send({books})
        }
      }
      if(post&&p==='/api/admin/devices'){
        check(str(d.id,32)&&['approve','revoke'].includes(d.action))
        const revoke=d.action==='revoke'
        check(run("UPDATE devices SET status=? WHERE id=? AND status!='revoked'"+(revoke?'':" AND status='pending'"),
          revoke?'revoked':'approved',d.id).changes,409,'state')
        if(revoke)for(const [s,id] of sockets)if(id===d.id){
          if(s===socket)res.once('finish',()=>s.destroy())
          else s.destroy()
        }
        return send({ok:true})
      }
      if(post&&p==='/api/admin/books'){
        check(['text','markdown','html','url'].includes(d.format)&&str(d.title??'',200)&&str(d.author??'',200))
        check(d.format==='url'?str(d.url,2048):str(d.body,2000000))
        check(!('image' in d)||str(d.image,6000000))
        const key=d.client_dedup_key??randomUUID()
        check(str(key,128)&&key.length)
        const existing=()=>get('SELECT id,content_version,client_dedup_key FROM books WHERE client_dedup_key=? OR id=(SELECT book FROM deliveries WHERE token=?)',key,key)
        if(existing())return send(existing())
        const parsed=await processContent(d)
        identify(socket)
        if(existing())return send(existing())
        const title=d.title?.trim()||parsed.title, author=d.author?.trim()||parsed.author
        const paragraphs=JSON.stringify(parsed.paragraphs)
        const image=parsed.image?Buffer.from(parsed.image,'base64'):null
        const url=d.format==='url'?d.url:''
        const same=get('SELECT id,content_version,client_dedup_key FROM books WHERE title=? AND author=? AND url=? AND paragraphs=? AND image IS ?',title,author,url,paragraphs,image)
        if(same){
          if(d.client_dedup_key)run('INSERT INTO deliveries VALUES(?,?)',key,same.id)
          return send(same)
        }
        return send(transaction(()=>{
          const id=run('INSERT INTO books(title,author,url,format,content_version,client_dedup_key,paragraphs,image) VALUES(?,?,?,?,?,?,?,?)',
            title,author,url,d.format,randomUUID(),key,paragraphs,image).lastInsertRowid
          assign(id,d.devices)
          return existing()
        }),201)
      }
      const route=p.match(/^\/api\/(admin\/)?books\/([1-9]\d{0,14})(?:\/(image|progress|resolve))?$/)
      check(route,404,'missing')
      const id=Number(route[2]),action=route[3]
      if(route[1]){
        check(post&&!action&&typeof d.pinned==='boolean'&&integer(d.rank))
        return send(transaction(()=>{
          check(run('UPDATE books SET pinned=?,rank=? WHERE id=?',+d.pinned,d.rank,id).changes,404,'missing')
          assign(id,d.devices)
          return {ok:true}
        }))
      }
      if(!admin)deny(!Object.hasOwn(d,'device')||d.device===me.id)
      const device=admin?d.device:me.id
      const row=str(device,32)&&get('SELECT progress FROM shelf WHERE book=? AND device=?',id,device)
      deny(admin||row)
      if(!post&&action==='image'){
        const img=get('SELECT image FROM books WHERE id=?',id)?.image
        check(img,404,'missing')
        return send(Buffer.from(img),200,'image/png')
      }
      const book=get('SELECT '+fields+',paragraphs FROM books WHERE id=?',id)
      check(book,404,'missing')
      book.paragraphs=JSON.parse(book.paragraphs)
      if(!post&&!action)return send(book)
      check(post&&['progress','resolve'].includes(action)&&row)
      const state=JSON.parse(row.progress),base=d.base_progress_version
      check(d.content_version===book.content_version,409,'content_version')
      check(integer(base))
      check(base<=state.progress_version,409,'version')
      function save(status){
        run('UPDATE shelf SET progress=? WHERE book=? AND device=?',JSON.stringify(state),id,device)
        return send(state,status)
      }
      if(action==='resolve'){
        check(state.status==='conflict'&&base===state.progress_version,409,'state')
        check(['current','incoming'].includes(d.choice))
        state.current=state[d.choice]
        delete state.incoming
        state.status='ok'
      }else{
        if(state.status==='conflict')return send(state,409)
        const {paragraph_index:i,char_offset:o=0}=d
        check(integer(i)&&i<book.paragraphs.length&&integer(o)&&o<=Array.from(book.paragraphs[i]).length)
        const position={paragraph_index:i,char_offset:o}
        if(base<state.progress_version){
          if(i===state.current.paragraph_index&&o===state.current.char_offset)return send(state)
          state.status='conflict'
          state.incoming=position
          return save(409)
        }
        state.current=position
      }
      state.progress_version++
      return save(200)
    }catch(e){
      if(!res.headersSent&&!socket.destroyed){
        if(e.code===401||e.code===403)res.setHeader('Connection','close')
        send({error:e.error||'internal'},Number.isInteger(e.code)&&e.error?e.code:500)
      }
    }
  })
  server.on('secureConnection',s=>{
    s.disableRenegotiation()
    const cert=s.getPeerX509Certificate()
    if(cert){
      sockets.set(s,get('SELECT id FROM devices WHERE der=?',cert.raw)?.id)
      s.once('close',()=>sockets.delete(s))
    }
  })
  server.on('close',()=>db.close())
  return server
}
module.exports=create
if(require.main===module)create().listen(8443,process.argv[2]||'127.0.0.1')
