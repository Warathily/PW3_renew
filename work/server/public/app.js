const $=s=>document.querySelector(s)
const form=$('form'), fields=form.elements
const devices='/api/admin/devices', books='/api/books', manage='/api/admin/books'
const note=text=>$('output').textContent=text
async function api(path,data){
  const r=await fetch(path,data?{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)}:{})
  if(!r.ok)throw Error('请求失败 '+r.status+'，请检查设备授权、内容或刷新进度。')
  return r.json()
}
function el(parent,type,text=''){
  const node=document.createElement(type)
  node.textContent=text
  parent.append(node)
  return node
}
function action(parent,text,fn){
  const b=el(parent,'button',text)
  b.onclick=async()=>{
    b.disabled=true
    try{await fn()}catch(e){note(e.message)}finally{b.disabled=false}
  }
  return b
}
function check(parent,name,on){
  const label=el(parent,'label'), box=el(label,'input')
  box.type='checkbox'
  box.checked=on
  label.append(' '+name)
  return box
}
let active=[]
function targets(parent,selected){
  parent.replaceChildren()
  if(!active.length)el(parent,'small','暂无已批准的 Kindle')
  for(const id of active)check(parent,id,selected.includes(id)).value=id
}
const chosen=parent=>Array.from(parent.querySelectorAll(':checked'),n=>n.value)
async function update(path,data){
  await api(path,data)
  await refresh()
  note('已保存')
}
const anchor=p=>'第 '+(p.paragraph_index+1)+' 段 · 偏移 '+p.char_offset
function showBook(book){
  const card=el($('#books'),'article')
  el(card,'h3',(book.pinned?'置顶 · ':'')+book.title)
  el(card,'small',book.author||'未署名')
  for(const r of book.readers){
    el(card,'p',r.device+'　'+(r.progress_version?anchor(r.current):'未读'))
    if(r.status==='conflict'){
      el(card,'p','离线冲突 · 请选择保留的位置')
      for(const choice of ['current','incoming']){
        action(card,(choice==='current'?'线上 ':'离线 ')+anchor(r[choice]),()=>
          update(books+'/'+book.id+'/resolve',{choice,device:r.device,content_version:book.content_version,base_progress_version:r.progress_version}))
      }
    }
  }
  const row=el(card,'div')
  row.className='row'
  const pin=check(row,'置顶',book.pinned)
  const rank=el(el(row,'label','序号'),'input')
  rank.type='number'
  rank.min=0
  rank.value=book.rank
  const group=el(card,'fieldset')
  targets(group,book.readers.map(r=>r.device))
  action(card,'保存编排与分配',()=>{
    const ids=chosen(group)
    if(book.readers.some(r=>!ids.includes(r.device))&&!confirm('取消分配会清除对应阅读进度，确认保存？'))return
    return update(manage+'/'+book.id,{pinned:pin.checked,rank:Number(rank.value),devices:ids})
  })
}
async function refresh(){
  const [registry,list]=await Promise.all([api(devices),api(books)])
  active=registry.devices.filter(d=>d.role==='kindle'&&d.status==='approved').map(d=>d.id)
  targets($('#targets'),chosen($('#targets')))
  $('#people').replaceChildren()
  for(const d of registry.devices){
    const card=el($('#people'),'article')
    el(card,'h3',d.id+(d.id===registry.self?'（本机）':''))
    el(card,'p',(d.role==='kindle'?'Kindle':'管理手机')+' · '+({approved:'已批准',pending:'待审批',revoked:'已撤销'})[d.status])
    el(card,'small','到期 '+new Date(d.expires).toLocaleDateString())
    el(card,'br')
    if(d.status==='pending')action(card,'批准',()=>update(devices,{id:d.id,action:'approve'}))
    if(d.status!=='revoked')action(card,'撤销',async()=>{
      if(!confirm('永久撤销 '+d.id+' 并断开其连接？'))return
      await api(devices,{id:d.id,action:'revoke'})
      if(d.id===registry.self)document.body.textContent='本机已撤销'
      else await refresh()
    }).className='danger'
  }
  $('#books').replaceChildren()
  if(!list.books.length)el($('#books'),'p','还没有文章')
  list.books.forEach(showBook)
}
fields.format.onchange=()=>{
  const web=fields.format.value==='url'
  fields.body.hidden=fields.url.required=web
  fields.url.hidden=fields.body.required=!web
  fields.url.disabled=!web
}
form.onsubmit=async e=>{
  e.preventDefault()
  const button=$('form button')
  button.disabled=true
  try{
    const d=Object.fromEntries(new FormData(form))
    d.devices=chosen($('#targets'))
    const file=$('[type=file]').files[0]
    if(file){
      if(file.size>4500000)throw Error('附图超过 4.5 MB')
      d.image=await new Promise((resolve,reject)=>{
        const reader=new FileReader()
        reader.onload=()=>resolve(reader.result.split(',')[1])
        reader.onerror=()=>reject(reader.error)
        reader.readAsDataURL(file)
      })
    }
    note('正在处理…')
    const result=await api(manage,d)
    form.reset()
    fields.format.onchange()
    await refresh()
    note('文章 #'+result.id+' 已在书库，重复投送保留原分配。')
  }catch(e){note(e.message)}finally{button.disabled=false}
}
$('#refresh').onclick=()=>refresh().then(()=>note('已刷新')).catch(e=>note(e.message))
fields.format.onchange()
$('#refresh').click()
