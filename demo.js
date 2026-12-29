'use strict'

const $ = (selector, parent = document) => parent.querySelector(selector)
const $$ = (selector, parent = document) => [...parent.querySelectorAll(selector)]
const escapeHTML = value => String(value).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;')
const clamp = (x,min,max) => Math.max(min,Math.min(x,max))
const two = n => String(n).padStart(2,'0')
const dayKey = d => [d.getFullYear(),two(d.getMonth()+1),two(d.getDate())].join('-')
const today = () => dayKey(new Date())
const desktop = $('#desktop')
const island = $('#island')
const popup = $('#popup')
const features = {
  music: ['音乐','Music','播放试听曲，拖动进度，查看同步歌词与频谱'],
  clipboard: ['剪贴板','ClipboardPaste','粘贴内容，按文本、图片和文件筛选'],
  projects: ['项目','FolderKanban','搜索项目，选择打开方式，预览示例文件'],
  memo: ['备忘录','NotebookText','新建多份笔记，内容自动保存在本浏览器'],
  todo: ['待办','ListTodo','安排时间，按日期查看创建和完成的事项'],
  launcher: ['应用启动器','LayoutGrid','搜索并打开网页桌面里的应用'],
  tools: ['工具集','Box','取色、框选截图、标注和悬浮缩放']
}
const apps = {
  guide:'访达', launcher:'启动台', music:'音乐', calendar:'日历', memo:'备忘录', todo:'提醒事项',
  projects:'VS Code', focus:'专注时钟', settings:'系统设置', island:'Seven Island', install:'下载',
  clipboard:'剪贴板', tools:'工具集'
}
const windowNames = {guide:'使用指南', release:'更新日志', install:'安装 Seven Island', settings:'Seven Island 设置', focus:'专注时钟', calendar:'日历'}
let toastTimer
function toast(message) {
  const el = $('#toast')
  el.hidden = false
  el.textContent = message
  clearTimeout(toastTimer)
  toastTimer = setTimeout(() => el.hidden = true, 2300)
}
function read(key, initial) {
  try { return JSON.parse(localStorage.getItem('seven-demo.'+key)) ?? initial }
  catch { return initial }
}
function save(key,value) {
  try { localStorage.setItem('seven-demo.'+key, JSON.stringify(value)) }
  catch { toast('浏览器存储不可用，内容将在当前页面保留') }
}


const defaults = {
  status:true, login:false, allDisplays:false, screen:'Built-in Retina Display', autoScreen:true,
  heightMode:'匹配真实刘海高度', height:38, plainMode:'匹配菜单栏高度', plainHeight:32,
  hover:true, openDelay:.3, closeDelay:.1, haptics:true, remember:false, wallpaper:false,
  order:Object.keys(features), hidden:[], tabs:true, panelSettings:true, colorBars:true, tint:true,
  light:true, slider:'白色', mirror:false, mirrorShape:'方形', face:false, source:'正在播放',
  live:true, preview:false, peek:'默认', timeout:3, fullscreen:'仅对媒体应用隐藏', spectrum:true, lyrics:true,
  slots:['none','previous','play','next','none'], hud:false, option:'打开系统设置', gradient:'分层',
  glow:false, accented:false, openHud:true, openPct:true, closedPct:false, hudStyle:'默认',
  history:true, limit:100, methods:['VS Code','Codex'], method:'VS Code', depth:1, showHidden:false,
  directory:'~/Projects', extra:[], applications:[], custom:false, accent:'#087cff', shadow:true,
  radius:true, extend:false, hideTitle:true, lockScreen:false, hideRecording:false, autoCheck:true, autoDownload:false,
  shortcuts:{capture:'F1',...Object.fromEntries(Object.keys(features).map((k,i)=>[k,'⌘'+(i+1)]))}
}
const prefs = {...defaults,...read('native',{})}
const compact = $('#compact')
const expanded = $('#expanded')
const popover = $('#popover')
let active = prefs.remember ? read('active','music') : 'music'
let pinned = false, running = true, reorder = false
let leaveTimer, hoverTimer, focusTimer, shortcutTimer
let pointerInside = false
const visibleTabs = () => prefs.order.filter(id=>!prefs.hidden.includes(id))
const currentTab = id => visibleTabs().includes(id) ? id : visibleTabs()[0]
function fitMenu() {
  const margin = (innerWidth - Math.min(602,innerWidth-12))/2 - 8
  const bar = $('#menubar')
  const status = $('#status')
  for (const item of $$('.compact-menu',bar)) item.classList.remove('compact-menu')
  if (island.classList.contains('open') && !status.hidden) {
    for (const selector of ['[data-icon=Search]','[aria-label^=电池]','[data-icon=Wifi]','#clock','[aria-label=控制中心]']) {
      if (status.offsetLeft >= innerWidth-margin) break
      $(selector,bar).classList.add('compact-menu')
    }
  }
  for (const item of $$('button',bar)) {
    const left = item.offsetLeft
    item.classList.toggle('covered',left+item.offsetWidth>margin && left<innerWidth-margin)
  }
}

function applyPrefs() {
  save('native',prefs)
  const external = prefs.screen==='Studio Display' && !prefs.allDisplays
  const mode = external ? prefs.plainMode : prefs.heightMode
  const height = mode==='自定义高度' ? (external ? prefs.plainHeight : prefs.height) : mode==='匹配菜单栏高度' && external ? 24 : 32
  desktop.style.setProperty('--closed-h',height+'px')
  desktop.style.setProperty('--accent-ui',prefs.custom ? prefs.accent : '#087cff')
  $('#status').hidden = !prefs.status || !running
  $('#mirror').hidden = !prefs.mirror
  $('#panel-settings').hidden = !prefs.panelSettings
  $('#tabs').hidden = !prefs.tabs
  for (const [key,enabled] of Object.entries({shadow:prefs.shadow,'fixed-radius':!prefs.radius,extended:prefs.extend,face:prefs.face})) island.classList.toggle(key,enabled)
  for (const [i,id] of prefs.order.entries()) {
    const b = $('#tab-'+id)
    b.hidden = prefs.hidden.includes(id)
    b.classList.toggle('trailing',i===prefs.order.findIndex((k,j)=>j>=5 && !prefs.hidden.includes(k)))
    $('#tabs').append(b)
  }
  const previous = Object.keys(features).find(key=>!$('#'+key).hidden)
  active = currentTab(active)
  if (!expanded.inert && active!==previous) openPanel(active)
  setWallpaper()
  fitMenu()
  $('#hint-text').textContent = matchMedia('(hover:none)').matches || !prefs.hover ? '轻点展开灵动岛':'悬停展开灵动岛'
  renderMusicSettings()
  renderProjects()
  renderApps()
  renderClips()
}
function openPanel(id = active, keyboard = false) {
  if (!running || desktop.classList.contains('capturing')) return
  clearTimeout(leaveTimer)
  clearTimeout(hoverTimer)
  clearTimeout(focusTimer)
  clearTimeout(shortcutTimer)
  hidePopover()
  closeMenu()
  desktop.classList.add('visited')
  $('#hint').inert = true
  island.classList.add('open')
  fitMenu()
  expanded.inert = false
  endPreview()
  compact.setAttribute('aria-expanded','true')
  compact.tabIndex = -1
  if(active==='todo') finishEdit()
  active = currentTab(id)
  save('active',active)
  if (active==='music') loadTrack()
  for (const key in features) {
    $('#'+key).hidden = key !== active
    const button = $('#tab-'+key)
    button.setAttribute('aria-selected',key === active)
    button.tabIndex = key === active ? 0 : -1
  }
  if (active==='todo') renderTasks()
  else island.style.removeProperty('--panel-h')
  if (keyboard) $('#tab-'+active).focus()
  else if (matchMedia('(hover:hover)').matches) {
    const field = $('#'+active+' :is(input[type=search],textarea,#new-task input)')
    if (field) focusTimer = setTimeout(()=>{
      if (!expanded.inert && !field.hidden && !$('#expanded :is(input,textarea):focus')) field.focus({preventScroll:true})
    },active==='projects'||active==='launcher'?300:30)
  }
}
function hidePopover() {
  const stream = $('video',popover)?.srcObject
  stream?.getTracks().forEach(t=>t.stop())
  popover.hidden = true
  popover.className = ''
  popover.replaceChildren()
}
function present(anchor,html) {
  hidePopover()
  popover.innerHTML = html
  popover.hidden = false
  positionPopover(anchor)
}
function positionPopover(anchor) {
  const r = anchor.getBoundingClientRect()
  popover.style.left = clamp(r.left+r.width/2-popover.offsetWidth/2,5,innerWidth-popover.offsetWidth-5)+'px'
  popover.style.top = clamp(r.bottom+7,5,innerHeight-popover.offsetHeight-6)+'px'
}
$('#mirror').onclick = async () => {
  present($('#mirror'),'<video autoplay playsinline muted></video>')
  const video = $('video',popover)
  if (prefs.mirrorShape==='圆形') popover.className = 'circle'
  try {
    const stream = await navigator.mediaDevices.getUserMedia({video:true,audio:false})
    if (video.isConnected) video.srcObject = stream
    else stream.getTracks().forEach(t=>t.stop())
  } catch { hidePopover(); toast('浏览器未能开启摄像头') }
}
function setPin(on) {
  pinned = on
  const button = $('#pin')
  button.setAttribute('aria-pressed',on)
  button.innerHTML = icon(on?'Lock':'LockOpen')
  button.title = on ? '取消面板常驻':'保持面板常驻'
}
function closePanel(restore = false) {
  clearTimeout(leaveTimer)
  clearTimeout(focusTimer)
  clearTimeout(hoverTimer)
  clearTimeout(shortcutTimer)
  hidePopover()
  if (active==='todo') finishEdit()
  if (island.contains(document.activeElement)) document.activeElement.blur()
  setPin(false)
  pointerInside=false
  island.classList.remove('open')
  fitMenu()
  expanded.inert = true
  compact.setAttribute('aria-expanded','false')
  compact.tabIndex = 0
  if (restore) compact.focus()
}
function deferClose() {
  clearTimeout(hoverTimer)
  clearTimeout(leaveTimer)
  leaveTimer = setTimeout(() => {
    if (!pinned && !reorder && popover.hidden && !island.matches(':hover')) closePanel()
  },prefs.closeDelay*1000)
}
for (const [id,[name,symbol]] of Object.entries(features)) {
  const tab = document.createElement('button')
  tab.id = 'tab-'+id
  tab.title = name
  tab.setAttribute('role','tab')
  tab.setAttribute('aria-label',name)
  tab.setAttribute('aria-controls',id)
  tab.innerHTML = icon(({projects:'ProjectIcon',clipboard:'Documents',launcher:'Rings',todo:'ListCircles',music:'Notes',memo:'MemoPad'})[id] || symbol,15)
  tab.onclick = () => openPanel(id)
  tab.onkeydown = e => {
    if (!['ArrowRight','ArrowLeft','Home','End'].includes(e.key)) return
    e.preventDefault()
    const ids = visibleTabs()
    const index = e.key === 'Home' ? 0 : e.key === 'End' ? ids.length-1 :
      (ids.indexOf(id) + (e.key === 'ArrowRight' ? 1 : -1) + ids.length) % ids.length
    openPanel(ids[index],true)
  }
  $('#tabs').append(tab)
}
$$('[data-icon]').forEach(el => {
  el.innerHTML = icon(el.dataset.icon)
  if (el.ariaLabel) el.title = el.ariaLabel
})
island.onpointerenter = e => {
  pointerInside=e.pointerType==='mouse'
  clearTimeout(leaveTimer)
  if (e.pointerType === 'mouse' && prefs.hover && expanded.inert && popup.hidden)
    hoverTimer = setTimeout(()=>openPanel(),prefs.openDelay*1000)
}
function leaveIsland() {
  if (!pointerInside) return
  pointerInside=false
  deferClose()
}
island.onpointerleave = leaveIsland
// A control can replace the hovered element while the pointer is stationary.
document.addEventListener('pointermove', e=>{
  if (e.pointerType!=='mouse') return
  if (island.contains(e.target)) pointerInside=true
  else leaveIsland()
})
document.documentElement.addEventListener('pointerleave',leaveIsland)
compact.onclick = e => openPanel(active, e.detail === 0)
$('#pin').onclick = () => setPin(!pinned)
$('#collapse').onclick = e => closePanel(!e.detail)


function updateDock() {
  const dock = $('#dock')
  const minimized = $$('.window[hidden]')
  dock.hidden = !minimized.length
  dock.innerHTML = minimized.map(win=>`<button data-open="${win.id}">${icon('AppWindow')}${escapeHTML(win.ariaLabel)}</button>`).join('')
}
function tick() {
  const d = new Date()
  const date = d.toLocaleDateString('zh-CN',{month:'long',day:'numeric',weekday:'short'})
  $('#clock').textContent = (innerWidth > 690 ? date+' ' : '')+two(d.getHours())+':'+two(d.getMinutes())
  tickTimer()
}

const menuItems = {
  island:['settings','capture','updates','-','restart','quit'],
  apple:['install','controls','-','settings','restart'],
  finder:['guide','install','release','github'],
  file:['install','capture'], view:['intro','wallpaper','fullscreen'],
  help:['guide','install','release','github']
}
const actions = {capture:'区域截图', settings:'设置', updates:'检查更新…', restart:'重启', quit:'退出', fullscreen:'切换全屏', controls:'控制中心', wallpaper:'切换壁纸'}
function closeMenu() {
  popup.onclick=null
  popup.hidden = true
  popup.replaceChildren()
  $$('#menubar [aria-expanded]').forEach(b => b.removeAttribute('aria-expanded'))
}
function showMenu(button,key) {
  const alreadyOpen = button.getAttribute('aria-expanded') === 'true'
  closeMenu()
  if (alreadyOpen) return
  if (!pinned) closePanel()
  button.setAttribute('aria-expanded','true')
  if (key === 'controls') {
    popup.innerHTML = `<label><b>控制中心</b> 电池 86%</label>
      <label>${icon('Sun')} 亮度 <input aria-label="亮度" type="range" value="${brightness}"></label>
      <label>${icon('Volume2')} 音量 <input aria-label="音量" type="range" value="${Math.round($('#audio').volume*100)}"></label>
      <label>${icon('Keyboard')} 键盘背光 <input aria-label="键盘背光" type="range" value="${keyboardLight}"></label>
      <button data-open="settings">${icon('Settings')} 灵动岛设置</button>`
    $$('input',popup).forEach((el,i) => el.oninput = () => adjust(i,Number(el.value)))
  } else {
    const windows = $$('.window').map(win=>win.id)
    const names = {...windowNames,...actions, pin:pinned?'解除常驻':'保持展开', intro:desktop.classList.contains('hide-intro')?'显示介绍':'隐藏介绍'}
    const items = key === 'window' ? [...windows,'-','calendar','focus','guide'] : menuItems[key]
    popup.innerHTML = items.map(id => {
      if (id === '-') return '<hr>'
      if (id === 'github') return `<a href="${$('#github').href}" target="_blank" rel="noopener">GitHub ↗</a>`
      const name = names[id] || features[id]?.[0] || $('#'+id).querySelector('header b').textContent
      const hint = {settings:'⌘,',quit:'⌘Q'}[id]
      return `<button role="menuitem" data-open="${id}">${escapeHTML(name)}${hint?'<kbd>'+hint+'</kbd>':''}</button>`
    }).join('')
  }
  popup.hidden = false
  popup.style.top = $('#menubar').offsetHeight+'px'
  popup.style.left = clamp(button.offsetLeft,4,innerWidth-popup.offsetWidth-4)+'px'
  popup.setAttribute('role',key==='controls'?'dialog':'menu')
  popup.dataset.menu = key
}

for (const item of $$('#menubar [data-menu]')) {
  item.onpointerenter=()=>{
    if (!popup.hidden && popup.getAttribute('role')==='menu' && popup.dataset.menu!=='shot' && item.getAttribute('aria-expanded')!=='true') showMenu(item,item.dataset.menu)
  }
}
let brightness = 100, keyboardLight = 60
let hudTimer
function adjust(channel,level) {
  if (channel===2) keyboardLight = level
  else if (channel===1) $('#audio').volume = level/100
  else {
    brightness = level
    $('#shade').style.opacity = (100-level)*.007
  }
  const hud = $('#hud')
  const inside = prefs.hud && !expanded.inert
  if (inside && !prefs.openHud) return
  hud.className = prefs.hud ? [inside?'in-panel':'replacement',prefs.hudStyle==='内嵌'?'inline':'',prefs.glow?'glow':'',prefs.gradient==='渐变'?'gradient':''].join(' ') : ''
  hud.style.setProperty('--fill',prefs.hud && prefs.accented?'var(--accent-ui)':'white')
  const percentage = !prefs.hud || (inside ? prefs.openPct : prefs.closedPct)
  hud.innerHTML = icon(channel===2 ? 'Keyboard' : channel===1 ? (level ? 'Volume2' : 'VolumeX') : 'Sun') + `<progress value="${level}" max="100"></progress> ${percentage ? level+'%':''}`
  hud.hidden = false
  clearTimeout(hudTimer)
  hudTimer = setTimeout(()=> hud.hidden = true,950)
}

function position(win,x,y) {
  win.style.left = clamp(x,0,win.parentNode.clientWidth-win.offsetWidth)+'px'
  win.style.top = clamp(y,0,win.parentNode.clientHeight-win.offsetHeight)+'px'
}
function movable(win,handle) {
  handle.onpointerdown = e => {
    if (e.target.closest('button') || win.classList.contains('max')) return
    const x = e.clientX-win.offsetLeft, y = e.clientY-win.offsetTop
    handle.setPointerCapture(e.pointerId)
    handle.onpointermove = event => position(win,event.clientX-x,event.clientY-y)
    handle.onlostpointercapture = () => handle.onpointermove = null
  }
}
function raise(win) {
  win.hidden = false
  updateDock()
  $$('.window').forEach(w => w.style.zIndex = w === win ? 2 : 1)
}
function showWindow(id, title, html) {
  let win = $('#win-'+id)
  if (!win) {
    win = document.createElement('section')
    win.className = 'window'
    win.id = 'win-'+id
    win.setAttribute('role','dialog')
    win.innerHTML = `<header><span class="traffic"><button aria-label="关闭">×</button><button aria-label="最小化">−</button><button aria-label="缩放">+</button></span><b></b></header><div class="window-body"></div>`
    $('#windows').append(win)
    const [close,min,max] = $$('button',win)
    close.onclick = () => { win.remove(); updateDock() }
    min.onclick = () => { win.hidden = true; updateDock() }
    max.onclick = () => { win.classList.toggle('max'); if (!win.classList.contains('max')) position(win,win.offsetLeft,win.offsetTop) }
    win.onpointerdown = () => raise(win)
    $('header',win).ondblclick = () => max.click()
    movable(win,$('header',win))
  }
  raise(win)
  $('header b',win).textContent = title
  win.setAttribute('aria-label',title)
  const content = $('.window-body',win)
  content.innerHTML = html
  const dx = ($$('.window').length-1)*19
  position(win,(innerWidth-win.offsetWidth)/2+dx,(win.parentNode.clientHeight-win.offsetHeight)/2+dx)
  updateDock()
  return content
}


function setWallpaper() {
  desktop.classList.toggle('scenic',prefs.wallpaper)
  $('#wallpaper').src = prefs.wallpaper ? 'assets/desktop/island.webp':'assets/showcase-2560.jpg'
}
function calendar(date = new Date()) {
  const y = date.getFullYear(), m = date.getMonth()
  const blanks = (new Date(y,m,1).getDay()+6)%7
  const body = showWindow('calendar','日历',`
    <div class="calendar-head"><button aria-label="上个月">${icon('ChevronLeft')}</button><b>${y} 年 ${m+1} 月</b><button aria-label="下个月">${icon('ChevronRight')}</button></div>
    <div class="calendar">${[...'一二三四五六日'].map(t=>'<span>'+t+'</span>').join('')}${'<i></i>'.repeat(blanks)}
    ${repeat(new Date(y,m+1,0).getDate(), i=>{
      const day = dayKey(new Date(y,m,i+1))
      return `<button data-day="${day}" class="${day===today()?'today':''}">${i+1}</button>`
    })}</div><p>选择日期查看当天的待办。</p>`)
  const [prev,next] = $$('button',body)
  prev.onclick = () => calendar(new Date(y,m-1,1))
  next.onclick = () => calendar(new Date(y,m+1,1))
  $$('[data-day]',body).forEach(b=>b.onclick = () => {
    body.parentElement.hidden = true
    showDay(b.dataset.day)
  })
}
let timerEnd = 0, remaining = 1500
function tickTimer() {
  if (timerEnd) {
    remaining = Math.max(0,Math.ceil((timerEnd-Date.now())/1000))
    if (!remaining) { timerEnd = 0; toast('专注结束，休息一下吧') }
  }
  const time = $('.focus h2')
  if (time) {
    time.textContent = two(Math.floor(remaining/60))+':'+two(remaining%60)
    $('.focus button').textContent = timerEnd?'暂停':'开始'
  }
}
function focusClock() {
  const body = showWindow('focus',windowNames.focus,'<div class="focus"><h2></h2><button></button> <button>重置</button></div>')
  const [toggle,reset] = $$('button',body)
  toggle.onclick = () => {
    if (!remaining) remaining = 1500
    timerEnd = timerEnd ? 0 : Date.now()+remaining*1000
    tickTimer()
  }
  reset.onclick = () => { timerEnd = 0; remaining = 1500; tickTimer() }
  tickTimer()
}

function launch(id, keyboard = false) {
  if (id === 'controls') return showMenu($('[aria-label="控制中心"]'),id)
  closeMenu()
  if (id==='restart' || id==='quit') {
    for (const shot of $$('.float-shot')) shot.dispatchEvent(new Event('dismiss'))
    $('#win-configure')?.remove()
    $('#win-update')?.remove()
    running = id==='restart'
    closePanel()
    island.hidden = !running
    desktop.classList.toggle('stopped',!running)
    $('.resume').hidden = running
    $('#win-settings')?.remove()
    active = prefs.remember ? currentTab(read('active','music')) : currentTab('music')
    if (!running) $('#audio').pause()
    updateDock()
    applyPrefs()
    return
  }
  if (!running && (features[id] || ['island','settings'].includes(id))) return launch('restart')
  if (id==='updates') return checkUpdates()
  if (features[id] || id === 'island') return openPanel(id === 'island' ? active : id,keyboard)
  if (id === 'pin') { openPanel(); return setPin(!pinned) }
  if (!pinned) closePanel()
  if (id.startsWith('win-')) return raise($('#'+id))
  if ($('#win-'+id)) return raise($('#win-'+id))
  switch (id) {
    case 'install':
    case 'release': {
      const body = showWindow(id,windowNames[id],$('#'+id+'-content').innerHTML)
      const link = $('#download').cloneNode(true)
      link.removeAttribute('id')
      link.textContent = '下载 macOS 版 · 2.1.13'
      link.className = 'blue'
      body.append(link)
      break
    }
    case 'guide':
      showWindow(id,windowNames.guide,`<div class="guide">${Object.entries(features).map(([key,[name,symbol,description]]) =>
        `<button data-open="${key}">${icon(symbol)}<b>${name}</b><small>${description}</small></button>`).join('')}</div>
        <p>按 F1 截图，按 Esc 收起面板。点击锁形按钮可让灵动岛保持展开。</p>
        <button data-open="install" class="blue">安装指南</button>`)
      break
    case 'intro':
      desktop.classList.toggle('hide-intro')
      $('#intro').inert = desktop.classList.contains('hide-intro')
      break
    case 'settings': settings(); break
    case 'focus': focusClock(); break
    case 'calendar': calendar(); break
    case 'wallpaper':
      prefs.wallpaper = !prefs.wallpaper
      save('native',prefs)
      setWallpaper()
      if ($('#win-settings')) settings()
      break
    case 'fullscreen':
      if (document.fullscreenElement) document.exitFullscreen()
      else if (desktop.requestFullscreen) desktop.requestFullscreen().catch(()=>toast('请用浏览器进入全屏'))
      else toast('请用浏览器进入全屏')
      break
    case 'capture':
    case 'sample': beginCapture(id); break
  }
}


document.addEventListener('pointerdown', e => {
  if (!e.target.closest('#popup,[data-menu],[data-open=controls]')) closeMenu()
  if (!e.target.closest('#popover,#schedule,#filter-day,[data-time],#mirror')) hidePopover()
  if (!expanded.inert && !pinned && !e.target.closest('#island,#popover,[data-open]')) closePanel()
})
document.addEventListener('click', e => {
  const el = e.target.closest('[data-menu],[data-open]')
  if (!el || el===popup) return
  if (el.dataset.menu) showMenu(el,el.dataset.menu)
  else launch(el.dataset.open, !e.detail)
})
document.addEventListener('keydown', e => {
  if (desktop.classList.contains('capturing') || e.isComposing || e.defaultPrevented) return
  if (recording) return recordShortcut(e)
  if (e.key==='Enter' && $('.wheels',popover) && !e.target.closest('button')) {
    e.preventDefault()
    return $('footer .blue',popover).click()
  }
  if (!popup.hidden && ['ArrowUp','ArrowDown','Enter'].includes(e.key)) {
    const entries = $$('button,a',popup)
    const i = entries.indexOf(document.activeElement)
    if (entries.length) {
      e.preventDefault()
      if (e.key==='Enter') entries[Math.max(i,0)].click()
      else entries[(i+(e.key==='ArrowUp'?(i<0?0:-1):1)+entries.length)%entries.length].focus()
    }
    return
  }
  if (e.key==='Escape') {
    if (!popup.hidden) closeMenu()
    else if (!popover.hidden) hidePopover()
    else if (!expanded.inert) closePanel(true)
    else $('.window[style*="z-index: 2"]:not([hidden]) .traffic button')?.click()
    return
  }
  if (!running) return
  const key = keyName(e)
  if (key==='⌘Q') {e.preventDefault();return launch('quit')}
  if (key==='⌘,') {e.preventDefault();return launch('settings')}
  if (key==='⌘⇧I' || key==='⇧⌘I') {
    e.preventDefault()
    if (!expanded.inert) return closePanel()
    openPanel()
    shortcutTimer = setTimeout(()=>{
      if (!pinned && !island.matches(':hover') && !$('#expanded :focus') && popover.hidden) closePanel()
    },3000)
    return
  }
  const target = Object.keys(prefs.shortcuts).find(id=>key && prefs.shortcuts[id]===key)
  if (!target) return
  e.preventDefault()
  if (target==='capture') return launch('capture')
  if (!visibleTabs().includes(target)) return
  if (!expanded.inert && active===target) closePanel()
  else openPanel(target)
})
window.addEventListener('resize', () => {
  closeMenu()
  hidePopover()
  tick()
  $$('.window:not(.max):not([hidden])').forEach(win=>position(win,win.offsetLeft,win.offsetTop))
})
tick()
new ResizeObserver(fitMenu).observe($('#menubar'))
setInterval(tick,1000)
setInterval(() => { if (timerEnd) tickTimer() },250)
