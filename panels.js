'use strict'

// Clipboard entries stay in memory. The web demo accepts explicit paste events.
const clips = [
  {type:'文本', text:'把 Mac 的刘海变成灵动岛'},
  {type:'图片', text:'Island.webp', url:'assets/desktop/island.webp'},
  {type:'文本', text:$('#github').href},
  {type:'文件', text:'Seven Island.dmg', link:$('#download').href},
  {type:'文本', text:'#549AFC'}
]
let clipType = '全部'
const clipSearch = $('#clipboard input')
const emptyList = text => `<p class="empty">${text}</p>`
const rowButton = (label,symbol,action) =>
  `<button aria-label="${label}" title="${label}" data-action="${action}">${icon(symbol,15)}</button>`
const matchesSearch = (text,field) => text.toLowerCase().includes(field.value.toLowerCase().trim())

function renderClips() {
  $('#types').innerHTML = ['全部','文本','图片','文件'].map(t =>
    `<button aria-pressed="${clipType===t}">${t}</button>`).join('')
  clips.splice(prefs.limit).forEach(c=>{ if (c.blob) URL.revokeObjectURL(c.url) })
  $('#clipboard .rows').innerHTML = clips.map((clip,i) => {
    if ((clipType!=='全部' && clipType!==clip.type) || !matchesSearch(clip.text,clipSearch)) return ''
    return `<div class="row" data-index="${i}"><button class="main" title="复制到剪贴板">
      ${icon(clip.url?'Image':clip.type==='文件'?'Folder':'Copy')}
      ${clip.url ? `<img alt="${escapeHTML(clip.text)}" src="${clip.url}">` : `<span class="text">${escapeHTML(clip.text)}</span>`}</button></div>`
  }).join('') || emptyList(clips.length?'没有匹配的项目':'复制文本、图片或文件以构建历史')
}
function remember(clip) {
  if (!prefs.history) { if (clip.blob) URL.revokeObjectURL(clip.url); return }
  const idx = clips.findIndex(c=> c===clip || (clip.type==='文本' && clip.text===c.text))
  if (idx >= 0) clips.splice(idx,1)
  clips.unshift(clip)
  renderClips()
}
function storeImage(blob,name) {
  remember({type:'图片',text:name,blob,url:URL.createObjectURL(blob)})
}
async function copyText(text) {
  remember({type:'文本',text})
  try {
    await navigator.clipboard.writeText(text)
    toast('已复制到剪贴板')
  } catch { toast('已加入岛内剪贴板，浏览器未授予复制权限') }
}
async function copyImage(blob) {
  try {
    const png = (async()=>{
      const bitmap = await createImageBitmap(blob)
      const canvas = document.createElement('canvas')
      canvas.width = bitmap.width
      canvas.height = bitmap.height
      canvas.getContext('2d').drawImage(bitmap,0,0)
      bitmap.close()
      return new Promise(resolve=>canvas.toBlob(resolve))
    })()
    await navigator.clipboard.write([new ClipboardItem({'image/png':png})])
    toast('已复制图片')
  } catch { toast('图片已保留在岛内剪贴板，浏览器未能复制图片') }
}
clipSearch.oninput = renderClips
$('#types').onclick = e => {
  if (!e.target.matches('button')) return
  clipType = e.target.textContent
  renderClips()
}
$('#clipboard .rows').onclick = async e => {
  const row = e.target.closest('.row')
  if (!row) return
  const clip = clips[row.dataset.index]
  if (!pinned) closePanel()
  if (clip.type === '图片') {
    remember(clip)
    try { await copyImage(clip.blob || await fetch(clip.url).then(r=>r.blob())) }
    catch { toast('请在本机预览网址中复制图片') }
  } else if (clip.type === '文件') {
    remember(clip)
    try { await navigator.clipboard.writeText(clip.link || clip.text); toast(clip.link?'已复制文件下载链接':'已复制文件名') }
    catch { toast('可在岛内查看文件名') }
  } else await copyText(clip.text)
}
function pasted(text,files=[]) {
  if (!prefs.history) return toast('剪贴板历史已关闭')
  if (!files.length && !text) return toast('剪贴板为空')
  clipSearch.value = ''
  clipType = '全部'
  if (files.length) {
    for (const f of files) {
      if (f.type.startsWith('image/')) storeImage(f,f.name)
      else remember({type:'文件',text:f.name})
    }
  } else remember({type:'文本',text})
  toast('已加入岛内剪贴板')
}
document.addEventListener('paste', e => {
  if (active!=='clipboard' || expanded.inert || e.target.closest?.('textarea,[contenteditable]') || !popover.hidden) return
  e.preventDefault()
  pasted(e.clipboardData.getData('text/plain'),[...e.clipboardData.files])
})

document.addEventListener('copy', () => {
  if (!running || !prefs.history) return
  const el = document.activeElement
  const text = el.matches('input,textarea') ? el.value.slice(el.selectionStart,el.selectionEnd) : getSelection().toString()
  if (text) remember({type:'文本',text})
})
renderClips()
const projectSearch = $('#projects input')
const projectCode = new Map()
function projectItems() {
  const paths = ['Studio','IslandDemo','Canvas','Seven Island','Focus Timer']
  if (prefs.depth>1) paths.push('Studio/Editor','Canvas/Assets')
  if (prefs.depth>2) paths.push('Studio/Editor/Sources')
  if (prefs.depth>3) paths.push('Studio/Editor/Sources/Tools')
  if (prefs.depth>4) paths.push('Studio/Editor/Sources/Tools/Preview')
  if (prefs.showHidden) paths.push('.config')
  return [...new Set([...prefs.extra,...paths.map(path=>prefs.directory+'/'+path)])].map(path=>{
    const parts = path.split('/')
    const name = parts.pop()
    return {name,path,detail:parts.join('/')}
  }).sort((a,b)=> (projectCode.get(b.path)?.time||0)-(projectCode.get(a.path)?.time||0))
}
function methodIcon(method) {
  if (method==='VS Code') return appIcon('projects')
  if (method==='Codex') return '<span class="codex-mark"></span>'
  return icon('AppWindow')
}
function renderProjects() {
  const alternatives = prefs.methods.filter(m=>m!==prefs.method)
  $('#projects .rows').innerHTML = projectItems().filter(p=>matchesSearch(p.path,projectSearch)).map(p=>
    `<div class="row" data-path="${escapeHTML(p.path)}">
       <button class="main" title="用${escapeHTML(prefs.method)}打开">${icon('Folder')}<span class="text">${escapeHTML(p.name)}<small>${escapeHTML(p.detail)}</small></span></button>
       ${alternatives.slice(0,3).map(m=>`<button data-method="${escapeHTML(m)}" class="app-method" title="用${escapeHTML(m)}打开">${methodIcon(m)}</button>`).join('')}
       ${alternatives.length>3?rowButton('更多打开方式','Ellipsis','more'):''}
     </div>`).join('') || emptyList('没有匹配的项目')
}
function openProject(project, editor = prefs.method) {
  if (!pinned) closePanel()
  else hidePopover()
  const entry = projectCode.get(project.path) || {code:`// ${project.name} · 网页示例\nimport SwiftUI\n\nstruct ContentView: View {\n    var body: some View {\n        Text("${project.name}")\n    }\n}`}
  entry.time = Date.now()
  projectCode.set(project.path,entry)
  renderProjects()
  const body = showWindow('project',project.name+' · '+editor,`
    <p>${escapeHTML(project.path)}/ContentView.swift</p>
    <textarea class="editor" spellcheck="false" aria-label="示例代码"></textarea>
    <button>${icon('Copy')} 复制代码</button><button data-open="projects">切换项目</button>`)
  const field = $('textarea',body)
  field.value = entry.code
  field.oninput = () => entry.code = field.value
  $('button',body).onclick = () => copyText(field.value)
}
$('#projects .rows').onclick = e => {
  const row = e.target.closest('.row')
  if (!row) return
  const project = projectItems().find(p=>p.path===row.dataset.path)
  const button = e.target.closest('button')
  if (button?.dataset.action==='more') {
    const methods = prefs.methods.filter(m=>m!==prefs.method).slice(3)
    present(button,methods.map(m=>`<button>${escapeHTML(m)}</button>`).join(''))
    $$('button',popover).forEach((b,i)=>b.onclick=()=>openProject(project,methods[i]))
  } else openProject(project,button?.dataset.method)
}
projectSearch.oninput = renderProjects
projectSearch.onkeydown = e => {
  if (e.key === 'Enter' && !e.isComposing) $('#projects .main')?.click()
}
const book = read('notes',{items:['周末清单\n\n带上相机和三脚架，去海边等日落。\n回家路上买一束白色的小雏菊。','本周计划\n\n整理照片，选出七张做成桌面壁纸。'],index:0})
const note = $('#memo textarea')

function renderNotes() {
  $('#notes').innerHTML = book.items.map((value,i)=>
    `<div><button aria-pressed="${i===book.index}">${escapeHTML(value.trim().split('\n')[0].slice(0,32) || '备忘录 '+(i+1))}</button>
      <button class="delete" aria-label="删除备忘录" title="删除备忘录">${icon('Trash2',11)}</button></div>`).join('')
  const selected = $('#notes [aria-pressed=true]')
  selected?.scrollIntoView({block:'nearest',inline:'nearest'})
  save('notes',book)
}
function selectNote(index,focus=true) {
  book.index = index
  note.value = book.items[index] || ''
  note.disabled = !book.items.length
  note.placeholder = note.disabled ? '点击右侧 + 创建备忘录':'记下待办、想法或临时内容…'
  renderNotes()
  if (focus) note.focus()
}
note.oninput = () => { book.items[book.index] = note.value; renderNotes() }
note.onfocus = () => { if ($('#notes .danger')) renderNotes() }
$('#notes').onclick = e => {
  const button = e.target.closest('button')
  if (!button) return
  const i = [...e.currentTarget.children].indexOf(button.parentNode)
  if (!button.classList.contains('delete')) return selectNote(i)
  if (!button.classList.contains('danger')) return confirmRemove(button,'备忘录')
  book.items.splice(i,1)
  selectNote(Math.max(0,Math.min(book.index-(i<book.index?1:0),book.items.length-1)))
}
function confirmRemove(button,kind) {
  button.classList.add('danger')
  button.setAttribute('aria-label','确认删除'+kind)
  button.innerHTML = icon('Trash2',11)+'?'
  button.onblur = ()=>{
    button.setAttribute('aria-label','删除'+kind)
    button.classList.remove('danger')
    button.innerHTML = icon('Trash2',11)
  }
}
$('#add-note').onclick = () => {
  book.items.push('')
  selectNote(book.items.length-1)
}
selectNote(book.index,false)
const appSearch = $('#launcher input')
function renderApps() {
  const items = {focus:'Focus Timer',island:'Seven Island',projects:'Visual Studio Code',calendar:'日历',memo:'备忘录',todo:'提醒事项',guide:'访达',settings:'系统设置',music:'音乐'}
  const entries = [...Object.entries(items),...prefs.applications.flatMap(path=>{
    const name=path.split('/').filter(Boolean).at(-1) || 'Studio'
    return [['focus',name+' Timer.jar',path],['memo',name+' Notes',path]]
  })]
  $('.apps').innerHTML = entries.filter(([id,name])=>matchesSearch(id+' '+name+' '+(apps[id]||''),appSearch))
    .map(([id,name,path])=>`<div class="row"><button class="main" data-app="${id}" title="${escapeHTML(path||'打开应用程序')}">${appIcon(id,'launcher')}<span class="text">${escapeHTML(name)}</span></button></div>`).join('') || emptyList('没有匹配的应用')
}
$('.apps').onclick = e=>{
  const button = e.target.closest('[data-app]')
  if (!button) return
  if (!pinned) closePanel()
  const id = button.dataset.app
  if (id==='projects') return openProject(projectItems()[0])
  launch(id==='island' ? 'settings':id)
}
appSearch.oninput = renderApps
appSearch.onkeydown = e => {
  if (e.key==='Enter' && !e.isComposing) $('.apps button')?.click()
}

const taskForm = $('#new-task'), taskInput = $('input',taskForm)
const tasks = read('tasks',['整理发布清单','检查演示素材','确认安装说明'].map((text,i)=>({
  text,created:today()+'T09:0'+i,done:i===2?today()+'T10:30':'',due:''
})))
let filter='today', grouping='created', week=today(), editing, editedDue, expandedTask, due=''
const timestamp = () => {
  const d = new Date()
  return dayKey(d)+'T'+two(d.getHours())+':'+two(d.getMinutes())
}
function weekDates() {
  const date = new Date(week+'T12:00')
  date.setDate(date.getDate()-(date.getDay()+6)%7)
  const days=Array.from({length:7},(_,i)=> {
    const day = new Date(date)
    day.setDate(day.getDate()+i)
    return dayKey(day)
  })
  return days.reverse().filter(day=>tasks.some(t=>t.created.startsWith(day) || t.done.startsWith(day)))
}
function matchingTasks(scope) {
  return tasks.filter(t=>{
    const date = t[grouping]?.slice(0,10)
    if (!date) return false
    if (scope==='all') return true
    if (scope==='today') return date===today() || (grouping==='created' && date<today() && (!t.done || t.done.startsWith(today())))
    return date===scope
  })
}
function renderTasks() {
  const dates = weekDates()
  $('#filters').innerHTML = ['today','all',...dates].map(day=>
    `<button data-filter="${day}" aria-pressed="${filter===day}">${day==='today'?'今天':day==='all'?'全部':day.slice(5).replace('-','/')}</button>`).join('')
  $('#classify').setAttribute('aria-pressed',grouping==='done')
  $('#classify').title = grouping==='done'?'按完成时间分类':'按创建时间分类'
  $('#classify').innerHTML = icon(grouping==='done'?'CircleCheck':'Clock3')
  const weekStart=new Date(today()+'T12:00')
  weekStart.setDate(weekStart.getDate()-(weekStart.getDay()+6)%7)
  const offset=(new Date(week+'T12:00')-weekStart)/86400000
  $('#filter-day').setAttribute('aria-pressed',offset<0 || offset>=6.5)
  const rows = matchingTasks(filter).sort((a,b)=>Number(!!a.done)-Number(!!b.done))
  if (filter==='all') rows.sort((a,b)=>b[grouping].slice(0,10).localeCompare(a[grouping].slice(0,10)))
  const list = $('#todo .rows')
  list.innerHTML = rows.map((task,i)=>{
    const date=filter==='today'?today():task[grouping].slice(0,10)
    const heading = filter==='all' && date!==rows[i-1]?.[grouping].slice(0,10) ? `<div class="group-title">${date}</div>`:''
    const times = ['due','done','created'].map((k,j)=>task[k] ? `<time class="${k}" title="${['计划于','完成于','创建于'][j]} ${task[k]}">${k==='due'?'◷ ':''}${task[k].slice(0,10)===date?'':task[k].slice(5,10).replace('-','/')+' '}${task[k].slice(11)}</time>`:'').join('')
    const index=tasks.indexOf(task)
    if (editing===task) return heading+`<form class="edit-task" data-i="${index}"><input aria-label="编辑待办内容" value="${escapeHTML(task.text)}" required><button type="button" data-time class="${editedDue?'scheduled':''}" title="计划时间">${icon('Clock3',14)}</button><button aria-label="保存修改">${icon('Check',14)}</button></form>`
    return heading+`<div class="row ${task.notified&&!task.done?'reminder':''}" data-i="${index}">
      <button aria-pressed="${!!task.done}" aria-label="将${escapeHTML(task.text)}标记为${task.done?'未':''}完成" data-action="toggle">${icon(task.done?'CircleCheck':'Circle',15)}</button>
      <button class="main ${task.done?'done':''}" data-action="edit"><span class="text">${escapeHTML(task.text)}</span></button>
      ${task===expandedTask ? `<div class="controls">${rowButton('编辑待办','SquarePen','edit')}<button draggable="true" aria-label="拖动排序" title="拖动排序">${icon('Menu',14)}</button>${rowButton('删除待办','Trash2','delete')}</div>` : times}
      <button class="more" aria-label="${task===expandedTask?'收起':'展开'}待办操作" data-action="more">${icon('MoreVertical',14)}</button></div>`
  }).join('') || emptyList('暂无待办')
  if (active==='todo') requestAnimationFrame(()=>{
    if (active==='todo') island.style.setProperty('--panel-h',clamp(116+Array.from(list.children).reduce((sum,r)=>sum+r.offsetHeight+4,0),180,480)+'px')
  })
}
function showDay(day) {
  finishEdit()
  filter = day
  if (day!=='all') week = day==='today'?today():day
  editing = expandedTask = null
  hidePopover()
  if (active!=='todo' || expanded.inert) openPanel('todo')
  else renderTasks()
}
function saveTasks() {
  save('tasks',tasks)
  renderTasks()
}
function dayPicker(container,day,choose) {
  const date=new Date(day+'T12:00')
  function showMonth() {
    const y=date.getFullYear(),m=date.getMonth()
    const blanks=(new Date(y,m,1).getDay()+6)%7
    container.innerHTML=`<div class="calendar-head"><button aria-label="上个月">${icon('ChevronLeft',14)}</button><b>${y} 年 ${m+1} 月</b><button aria-label="下个月">${icon('ChevronRight',14)}</button></div>
      <div class="calendar">${[...'一二三四五六日'].map(t=>'<span>'+t+'</span>').join('')}${'<i></i>'.repeat(blanks)}
      ${repeat(new Date(y,m+1,0).getDate(),i=>{
        const value=dayKey(new Date(y,m,i+1))
        return `<button data-day="${value}" class="${value===day?'selected-day':value===today()?'today':''}">${i+1}</button>`
      })}</div>`
    $$('.calendar-head button',container).forEach((b,i)=>b.onclick=()=>{date.setDate(1);date.setMonth(m+(i?1:-1));showMonth()})
    $$('[data-day]',container).forEach(b=>b.onclick=()=>{
      day=b.dataset.day
      showMonth()
      choose(day)
    })
  }
  showMonth()
}
function scheduleTime(anchor,task) {
  if (!popover.hidden && $('.wheels',popover)) return hidePopover()
  const time = (task?editedDue:due) || timestamp()
  let day=time.slice(0,10)
  const clocks=time.slice(11).split(':').map(Number)
  const wheel=(label,n)=>`<div class="wheel" aria-label="${label}" tabindex="0" role="spinbutton" aria-valuemin="0" aria-valuemax="${n-1}">${repeat(n,i=>'<button tabindex="-1">'+two(i)+'</button>')}</div>`
  present(anchor,`<div class="wheels"><div class="month"></div>${wheel('小时',24)}<span>:</span>${wheel('分钟',60)}</div><footer><button>${task?'清除时间':'现在'}</button><button class="blue">确认</button></footer>`)
  dayPicker($('.month',popover),day,value=>day=value)
  $$('.wheel',popover).forEach((el,index)=>{
    function update() {
      clocks[index]=Math.round(el.scrollTop/24)
      el.setAttribute('aria-valuenow',clocks[index])
      $$('button',el).forEach((btn,i)=>btn.setAttribute('aria-pressed',i===clocks[index]))
    }
    el.scrollTop=clocks[index]*24
    update()
    el.onscroll=update
    el.onclick=e=>{
      if (e.target.matches('button')) el.scrollTo({top:Number(e.target.textContent)*24,behavior:'smooth'})
    }
    el.onkeydown=e=>{
      if (['ArrowUp','ArrowDown'].includes(e.key)) {
        e.preventDefault()
        el.scrollTop+=e.key==='ArrowUp'?-24:24
      }
    }
  })
  $$('footer button',popover).forEach((button,i)=>button.onclick=()=>{
    const value=i?day+'T'+clocks.map(two).join(':'):''
    if (task) editedDue=value
    else due=value
    anchor.title=value.replace('T',' ') || '计划时间'
    anchor.classList.toggle('scheduled',!!value)
    hidePopover()
    if (task) $('.edit-task input')?.focus()
    else taskInput.focus()
  })
  positionPopover(anchor)
}
$('#schedule').onclick=e=>scheduleTime(e.currentTarget)
$('#classify').onclick=()=>{finishEdit();grouping=grouping==='done'?'created':'done';showDay(filter)}
$('#filter-day').onclick=()=>{
  if (!popover.hidden && !$('.wheels',popover)) return hidePopover()
  if (editing) {finishEdit();renderTasks()}
  present($('#filter-day'),'<div class="month"></div>')
  dayPicker($('.month',popover),week,showDay)
  positionPopover($('#filter-day'))
}
$('#filters').onclick = e=>{ if (e.target.dataset.filter) showDay(e.target.dataset.filter) }
$('#filters').oncontextmenu = e=>{
  const scope=e.target.dataset.filter
  if (!scope) return
  e.preventDefault()
  const remove=matchingTasks(scope)
  present(e.target,'<button class="danger" '+(remove.length?'':'disabled')+'>清空全部</button>')
  $('button',popover).onclick=()=>{
    present(e.target,`<p>清空选中的 ${remove.length} 条待办？</p><footer><button>取消</button><button>确认清空</button></footer>`)
    $('button',popover).onclick=hidePopover
    $('button:last-child',popover).onclick=()=>{
      tasks.splice(0,tasks.length,...tasks.filter(t=>!remove.includes(t)))
      hidePopover()
      saveTasks()
    }
  }
}
taskInput.oninput=()=> $('button:last-child',taskForm).disabled=!taskInput.value.trim()
taskForm.onsubmit=e=>{
  e.preventDefault()
  if (!taskInput.value.trim()) return
  tasks.unshift({text:taskInput.value.trim(),created:timestamp(),done:'',due})
  due=''
  taskInput.value=''
  taskInput.oninput()
  $('#schedule').classList.remove('scheduled')
  $('#schedule').title='计划时间'
  grouping='created'
  showDay('today')
  saveTasks()
  taskInput.focus()
}
const taskRows=$('#todo .rows')
taskRows.onclick=e=>{
  const row=e.target.closest('[data-i]')
  const button=e.target.closest('button')
  if (!row || !button) return
  const task=tasks[row.dataset.i]
  if (button.hasAttribute('data-time')) return scheduleTime(button,task)
  if (!button.dataset.action) return
  finishEdit()
  switch (button.dataset.action) {
    case 'edit': editing=task;editedDue=task.due;expandedTask=null;break
    case 'toggle': task.done=task.done?'':timestamp();task.notified=false;break
    case 'more': expandedTask=expandedTask===task?null:task; break
    case 'delete':
      if (!button.classList.contains('danger')) return confirmRemove(button,'待办')
      tasks.splice(row.dataset.i,1)
      break
    default: return
  }
  saveTasks()
  $('.edit-task input')?.focus()
}
function finishEdit(discard=false) {
  if (!editing) return
  const text=$('.edit-task input')?.value.trim()
  if (text && !discard) {
    editing.text=text
    if (editing.due!==editedDue) {
      editing.due=editedDue
      editing.notified=false
    }
    save('tasks',tasks)
  }
  editing=null
}
taskRows.onsubmit=e=>{
  e.preventDefault()
  finishEdit()
  renderTasks()
}
taskRows.onkeydown=e=>{
  if (e.key==='Escape' && editing && popover.hidden) {
    e.preventDefault()
    finishEdit(true)
    renderTasks()
  }
}
let draggedTask
taskRows.ondragstart=e=>{
  draggedTask=tasks[e.target.closest('[data-i]').dataset.i]
  reorder=true
  e.dataTransfer.setData('text/plain',draggedTask.text)
}
taskRows.ondragover=e=>e.preventDefault()
taskRows.ondragend=()=>{reorder=false;draggedTask=null}
taskRows.ondrop=e=>{
  e.preventDefault()
  const row=e.target.closest('[data-i]')
  if (!row || !draggedTask) return
  const source=draggedTask
  const target=tasks[row.dataset.i]
  taskRows.ondragend()
  if (!!target.done!==!!source.done || (filter==='all' && target[grouping].slice(0,10)!==source[grouping].slice(0,10))) return
  tasks.splice(tasks.indexOf(source),1)
  tasks.splice(row.dataset.i,0,source)
  saveTasks()
}
setInterval(()=>{
  if (!running || editing || reorder || !popover.hidden || desktop.classList.contains('capturing') || ($('#expanded :focus') && !expanded.inert)) return
  const next=tasks.find(t=>t.due && !t.done && !t.notified && t.due<=timestamp())
  if (!next || !visibleTabs().includes('todo')) return
  next.notified=true
  grouping='created'
  showDay('today')
  saveTasks()
  $('.reminder')?.scrollIntoView({block:'nearest'})
},3000)
