'use strict'

const sections = {
  general:['通用','Settings'], appearance:['外观','Eye'], media:['媒体','MonitorPlay'],
  hud:['系统提示','Gauge'], clipboard:['剪贴板','Clipboard'], projects:['项目','Folder'],
  launcher:['应用启动器','LayoutGrid'], advanced:['高级','ServerCog'], about:['关于','Info']
}
let section = 'general', recording = null, dragging = null
const group = (title,content,footer='') => `<section class="pref-group">${title?'<h3>'+title+'</h3>':''}<div class="pref-rows">${content}</div>${footer?'<small>'+footer+'</small>':''}</section>`
const cell = (label,content='',description='') => `<div class="pref-row"><div>${label}${description?'<small>'+description+'</small>':''}</div>${content}</div>`
const toggle = (key,label,disabled=false,description='') => cell(label,`<input aria-label="${label}" data-key="${key}" role="switch" type="checkbox" ${prefs[key]?'checked':''} ${disabled?'disabled':''}>`,description)
const options = (list,value) => list.map(s=>`<option ${s===value?'selected':''}>${escapeHTML(s)}</option>`).join('')
const selectPref = (key,label,list,disabled=false) => cell(label,`<select data-key="${key}" aria-label="${label}" ${disabled?'disabled':''}>${options(list,prefs[key])}</select>`)
const rangePref = (key,label,min,max,step,unit='')=>cell(label,`<output>${prefs[key].toFixed(step<1?1:0)}${unit}</output><input data-key="${key}" type="range" aria-label="${label}" min="${min}" max="${max}" value="${prefs[key]}" step="${step}" data-unit="${unit}">`)
const countPref = (key,label,min,max,step,unit='')=> cell(label,`<output>${prefs[key]}${unit}</output><input type="number" min="${min}" max="${max}" step="${step}" value="${prefs[key]}" aria-label="${label}" data-key="${key}">`)
const prefButton = (id,label,disabled=false)=>`<button data-pref="${id}" ${disabled?'disabled':''}>${label}</button>`
const keyRow = (id,label)=>cell(label,`<div class="recorder"><button data-record="${id}" aria-label="录制${label}快捷键">${escapeHTML(prefs.shortcuts[id]||'录制快捷键')}</button>${prefs.shortcuts[id]?'<button aria-label="移除快捷键" data-unbind="'+id+'">'+icon('CircleX',14)+'</button>':''}</div>`)
const controlButton = (key,i) => `<button draggable="true" title="${controlTypes[key][0]}" aria-label="${controlTypes[key][0]}" ${i==null?'data-assign="'+key+'"':'data-slot="'+i+'"'}>${key==='none'?i+1:icon(controlTypes[key][1],17)}</button>`
const folderTitle = (name,path) => `<span class="dir">${icon('Folder')}<span>${escapeHTML(name)}<small>${escapeHTML(path)}</small></span></span>`
const directoryRows = (key)=>prefs[key].map((path,i)=>cell(folderTitle('',path),prefButton(key+'-'+i,icon('MinusCircle',15)))).join('')
const sizeModes=['匹配真实刘海高度','匹配菜单栏高度','自定义高度']
const webNote='网页体验中的系统设置保存在此浏览器。安装 Mac 版后可控制本机。'

function settingsContent() {
  switch(section) {
    case 'general':
      return group('系统功能',
        toggle('status','显示菜单栏图标')+toggle('login','开机启动')+toggle('allDisplays','在所有显示器上显示')+
        selectPref('screen','首选显示器',['Built-in Retina Display','Studio Display'],prefs.allDisplays)+
        toggle('autoScreen','自动切换显示器',prefs.allDisplays))+
        group('快捷键',keyRow('capture','区域截图')+cell('<button data-open="capture">开始截图</button>'),'默认使用 Fn + F1。键盘设为标准功能键时，直接按 F1。')+
        group('标签页快捷键',visibleTabs().map(id=>keyRow(id,features[id][0])).join(''),'再按一次当前标签页的快捷键即可收起面板。浏览器占用的按键可在这里重新录制。')+
        group('刘海尺寸',selectPref('heightMode','带刘海显示器上的刘海高度',sizeModes)+
        (prefs.heightMode===sizeModes[2]?rangePref('height','自定义刘海大小',15,45,1):'')+
        selectPref('plainMode','无刘海显示器上的刘海高度',[sizeModes[1],sizeModes[0],sizeModes[2]])+
        (prefs.plainMode===sizeModes[2]?rangePref('plainHeight','自定义刘海大小',0,40,1):''))+
        group('刘海行为',toggle('hover','悬停时打开刘海')+toggle('haptics','启用触觉反馈')+toggle('remember','记住上次的标签页')+
        (prefs.hover?rangePref('openDelay','悬停延迟',0,1,.1,' 秒'):'')+rangePref('closeDelay','收回延迟',0,1,.1,' 秒'),webNote)
    case 'appearance':
      return group('常规',toggle('panelSettings','在刘海区域显示设置图标'))+
        group('标签页',toggle('tabs','始终显示标签页')+prefs.order.map(id=>{
          const visible=!prefs.hidden.includes(id)
          return `<div class="pref-row reorder" draggable="true" data-sort="${id}">${icon('Menu',13)}${icon(features[id][1],16)}<div>${features[id][0]}</div>
            <input type="checkbox" role="switch" aria-label="显示${features[id][0]}" data-visible="${id}" ${visible?'checked':''} ${visible && visibleTabs().length===1?'disabled':''}></div>`
        }).join(''),'拖拽标签行调整顺序。前五个位置在刘海左侧，后两个在右侧。至少保留一个可见标签页。')+
        group('媒体',toggle('colorBars','彩色频谱图')+toggle('tint','播放器色调')+toggle('light','启用专辑封面后的模糊效果')+
        selectPref('slider','滑块颜色',['白色','匹配专辑封面','强调色']))+
        group('自定义音乐实时活动动画',cell('使用音乐可视化频谱','<input type="checkbox" role="switch" aria-label="使用音乐可视化频谱" checked disabled>'))+
        group('其他功能',toggle('mirror','启用镜像')+selectPref('mirrorShape','镜像形状',['圆形','方形'])+toggle('face','空闲时显示趣味面部动画'))
    case 'media':
      return group('音乐源',selectPref('source','音乐源',['正在播放','Apple Music','网易云音乐','QQ 音乐','LX Music','Spotify','YouTube Music']),'网页播放器使用两首原创试听曲，歌词为同步展示示例。')+
        group('音乐播放实时活动',toggle('live','显示音乐实时活动')+toggle('preview','播放变化时显示预览')+selectPref('peek','预览样式',['默认','内嵌'])+
        countPref('timeout','媒体无操作超时',0,10,1,' 秒')+selectPref('fullscreen','全屏行为',['对所有应用隐藏','仅对媒体应用隐藏','从不隐藏']))+
        group('媒体控制',`<div class="music-slots"><b>布局预览</b><div>${prefs.slots.map(controlButton).join('')}</div>
        <small>在预览中拖拽项目以重新排序，或从面板拖入</small>
        <div>${Object.keys(controlTypes).filter(k=>k!=='none').map(k=>controlButton(k)).join('')}</div>
        ${prefButton('clearSlot','清空插槽')}${prefButton('resetSlots','恢复默认')}</div>`+
        toggle('spectrum','显示实时频谱',false,'使用系统音频录制权限分析播放器声音。关闭后仍可同步歌词。')+toggle('lyrics','在音乐中显示歌词')+
        (prefs.lyrics?cell('当前歌曲 · 网页示例 · 逐行同步')+cell(prefButton('lyrics','授权读取 Apple Music 歌词缓存…')):''),'自定义音乐播放器中显示的控制按钮。歌词在展开的音乐视图中显示。')
    case 'hud':
      return group('',toggle('hud','替换系统提示',false,'通过刘海面板显示音量、屏幕亮度和键盘背光提示。')+(prefs.hud ? cell(prefButton('permission','请求辅助功能权限')):''),'网页体验可在右上角控制中心调节音量、亮度和键盘背光。')+
        group('常规',selectPref('option','按住 ⌥ 键并按媒体键时',['打开系统设置','显示系统提示','无操作'],!prefs.hud)+
        selectPref('gradient','进度条样式',['分层','渐变'],!prefs.hud)+toggle('glow','启用发光效果',!prefs.hud)+toggle('accented','使用强调色着色进度条',!prefs.hud))+
        group('打开刘海',toggle('openHud','在展开的刘海面板内显示系统提示',!prefs.hud)+toggle('openPct','显示百分比',!prefs.hud || !prefs.openHud))+
        group('关闭刘海',selectPref('hudStyle','提示样式',['默认','内嵌'],!prefs.hud)+toggle('closedPct','显示百分比',!prefs.hud))
    case 'clipboard':
      return group('剪贴板',toggle('history','启用剪贴板历史')+countPref('limit','剪贴板项目数',10,100,10)+cell(prefButton('clear','清除剪贴板历史')),
        '可在网页内复制文本，或在剪贴板页按 ⌘V 粘贴文本、图片和文件。历史保留至页面刷新。')
    case 'projects':
      return group('打开方式',selectPref('method','点击项目时打开',prefs.methods)+
        prefs.methods.map((name,i)=>cell(`<span class="method">${methodIcon(name)}${escapeHTML(name)}</span>`,
          prefButton('edit-'+i,icon('Pencil',14))+prefButton('remove-'+i,icon('MinusCircle',15),prefs.methods.length===1))).join('')+
        cell(prefButton('addMethod','添加应用…'),prefButton('advancedMethod','高级配置…')),'网页中预览示例项目。自定义启动参数将保存在此浏览器。')+
        group('扫描目录',rangePref('depth','扫描深度',1,5,1)+toggle('showHidden','包含隐藏文件夹')+
        cell(folderTitle('',prefs.directory),prefButton('browse','浏览...')+prefButton('resetDir','重置'))+cell(prefButton('refresh','刷新')),'Seven Island 会列出配置目录中指定扫描深度内的文件夹。')+
        group('独立文件夹',(directoryRows('extra')||cell('尚无独立文件夹'))+cell(prefButton('extra','添加独立文件夹...')),'独立文件夹会直接作为项目列出。支持以点（.）开头的隐藏文件夹。')
    case 'launcher':
      return group('默认目录',cell(folderTitle('应用程序','/Applications'))+cell(folderTitle('系统应用程序','/System/Applications')))+
        group('其他目录',directoryRows('applications')+cell(prefButton('applications','添加目录…')),'可添加示例目录，预览 .app 和 .jar 应用。')
    case 'advanced':
      return group('强调色',cell('强调色',`<div class="pref-segment"><button aria-pressed="${!prefs.custom}" data-pref="system">系统</button><button aria-pressed="${prefs.custom}" data-pref="custom">自定义</button></div>`)+
        (prefs.custom ? cell('颜色预设',`<div class="palette">${['087cff','af52de','ff2d55','ff453a','ff9500','ffcc00','34c759','8e8e93'].map(c=>`<button title="#${c}" data-accent="#${c}" style="background:#${c}"></button>`).join('')}</div>`)+cell('选择颜色',`<input aria-label="选择颜色" type="color" data-key="accent" value="${prefs.accent}">`):cell('使用系统强调色','','您的 macOS 系统强调色')),'选择系统强调色或自定义颜色。')+
        group('窗口外观',toggle('shadow','启用窗口阴影')+toggle('radius','圆角缩放'))+
        group('窗口行为',toggle('extend','扩展悬停区域')+toggle('hideTitle','隐藏标题栏')+toggle('lockScreen','在锁屏时显示刘海')+toggle('hideRecording','在录屏时隐藏'),webNote)
    case 'about':
      return group('版本信息',cell('版本名称','Flying Rabbit 🐇🪽')+cell('版本','2.1.13 (2113)')+
        cell('<button data-open="updates">检查更新…</button>'))+
        group('软件更新',toggle('autoCheck','自动检查更新')+toggle('autoDownload','自动下载更新',!prefs.autoCheck))+
        group('',cell(`<a href="${$('#github').href}" target="_blank" rel="noopener">GitHub ↗</a>`))+
        '<div class="about"><img src="assets/icon.png" alt=""><b>Seven Island</b><p>Seven Island 团队用心制作 🫶🏻</p></div>'
  }
}

function settings() {
  const body=showWindow('settings','Seven Island 设置','<aside></aside><div class="pref-content"></div>')
  const win=body.parentNode
  $('header',win).insertAdjacentHTML('beforeend','<button data-open="quit">退出应用</button>')
  body.onclick=handleSetting
  body.onchange=e=>changeSetting(e.target)
  body.oninput=e=>{
    const el=e.target
    if (el.type!=='range') return
    prefs[el.dataset.key]=Number(el.value)
    el.previousElementSibling.textContent=prefs[el.dataset.key].toFixed(Number(el.step)<1?1:0)+el.dataset.unit
    applyPrefs()
  }
  body.ondragstart=e=>{
    const el=e.target.closest('[draggable]')
    if (!el) return
    dragging={...el.dataset}
    e.dataTransfer.setData('text/plain',el.title || el.textContent)
  }
  body.ondragend=()=>dragging=null
  body.ondragover=e=>{ if (dragging) e.preventDefault() }
  body.ondrop=e=>{
    e.preventDefault()
    if (!dragging) return
    const row=e.target.closest('[data-sort]')
    const slot=e.target.closest('[data-slot]')
    if (row && dragging.sort) {
      const order=[...prefs.order], dest=order.indexOf(row.dataset.sort)
      order.splice(dest,0,...order.splice(order.indexOf(dragging.sort),1))
      prefs.order=order
    }
    if (slot) setSlot(+slot.dataset.slot,dragging.assign||prefs.slots[+dragging.slot])
    dragging=null
    refreshSettings()
  }
  drawSettings(true)
}
function drawSettings(reset=false) {
  const body=$('#win-settings .window-body')
  if (!body) return
  const content=$('.pref-content',body)
  const scroll=reset?0:content.scrollTop
  $('#win-settings header b').textContent=sections[section][0]
  $('#win-settings [data-open=quit]').hidden=section!=='general'
  $('aside',body).innerHTML=Object.entries(sections).map(([id,[title,symbol]])=>
    `<button data-section="${id}" aria-pressed="${section===id}" title="${title}" aria-label="${title}">${icon(symbol,16)}<span>${title}</span></button>`).join('')
  content.innerHTML=settingsContent()
  content.scrollTop=scroll
}
function refreshSettings() {
  applyPrefs()
  drawSettings()
}
function changeSetting(el) {
  if (el.dataset.visible) {
    const name=el.dataset.visible
    prefs.hidden=el.checked?prefs.hidden.filter(k=>k!==name):[...prefs.hidden,name]
  } else if (el.dataset.key) {
    const key=el.dataset.key
    if (el.type==='number'||el.type==='range') {
      prefs[key]=clamp(Math.round(+el.value/+el.step)*+el.step,+el.min,+el.max)
    } else prefs[key]=el.type==='checkbox'?el.checked:el.value
    if (key==='tabs'&&!prefs.tabs) {prefs.remember=false;active=currentTab('music')}
    if (key==='remember'&&prefs.remember) prefs.tabs=true
    if (key==='hudStyle' && prefs.hudStyle==='内嵌') {prefs.glow=false;prefs.gradient='分层'}
    if (['login','lockScreen','haptics','autoDownload','autoCheck','autoScreen','allDisplays'].includes(key)) toast(webNote)
  } else return
  refreshSettings()
}
let slotIndex=0
function setSlot(index,key) {
  if (!controlTypes[key]) return
  const slots=[...prefs.slots]
  const from=slots.indexOf(key)
  if (from>=0 && key!=='none') slots[from]=slots[index]
  slots[index]=key
  prefs.slots=slots
}
function keyName(e) {
  if (['Meta','Control','Alt','Shift','Dead'].includes(e.key)) return ''
  const key=e.code.startsWith('Key')?e.code.slice(3):e.key.toUpperCase()
  return (e.ctrlKey?'⌃':'')+(e.altKey?'⌥':'')+(e.shiftKey?'⇧':'')+(e.metaKey?'⌘':'')+key
}
function recordShortcut(e) {
  if (!recording?.isConnected) { recording=null; return }
  e.preventDefault()
  const key=keyName(e)
  if (e.key==='Escape') {recording=null;drawSettings();return}
  if (!key) return
  if (!e.metaKey && !e.ctrlKey && !e.altKey && !/^F\d+$/.test(key)) return toast('请同时按住一个修饰键')
  const id=recording.dataset.record
  if (['⌘,','⌘Q','⇧⌘I'].includes(key) || Object.entries(prefs.shortcuts).some(([k,v])=>k!==id && v===key)) return toast('此快捷键已被占用')
  prefs.shortcuts[id]=key
  recording=null
  refreshSettings()
}
function handleSetting(e) {
  const b=e.target.closest('button')
  if (!b) return
  const {section:page,key,record,unbind,slot,assign,accent,pref}=b.dataset
  if (page) { section=page;drawSettings(true);return }
  if (record) { recording=b;b.textContent='按下快捷键…';b.onblur=()=>{if(recording===b){recording=null;b.textContent=prefs.shortcuts[record]||'录制快捷键'}};return }
  if (unbind) prefs.shortcuts[unbind]=''
  else if (slot!==undefined) {
    slotIndex=Number(slot)
    $$('.music-slots [data-slot]').forEach(el=>el.classList.toggle('chosen',el===b))
    return
  } else if (assign) setSlot(slotIndex,assign)
  else if (accent) prefs.accent=accent
  else if (pref==='resetSlots') prefs.slots=[...defaults.slots]
  else if (pref==='clearSlot') setSlot(slotIndex,'none')
  else if (pref==='custom'||pref==='system') prefs.custom=pref==='custom'
  else if (pref==='clear') {
    clips.splice(0).forEach(c=>{if(c.blob) URL.revokeObjectURL(c.url)})
    toast('已清除剪贴板历史')
  } else if (pref==='refresh') toast('项目列表已刷新')
  else if (pref==='resetDir') prefs.directory=defaults.directory
  else if (pref==='permission'||pref==='lyrics') return launch('install')
  else if (pref) return configureDirectory(pref)
  else return
  refreshSettings()
}
function configureDirectory(action) {
  const [name,index]=action.split('-')
  const editor=['addMethod','advancedMethod','edit'].includes(name)
  const key=name==='remove'?'methods':name
  if (index!=null && name!=='edit') {
    prefs[key]=prefs[key].filter((_,i)=>i!==+index)
    if (!prefs.methods.includes(prefs.method)) prefs.method=prefs.methods[0]
    refreshSettings()
    return
  }
  const old=editor?prefs.methods[index]:null
  const value=old || (editor?'':name==='browse'?prefs.directory:name==='extra'?'~/Documents/Studio':'~/Applications')
  const config=prefs.configs?.[old] || {}
  const body=showWindow('configure',editor?'打开方式':'选取目录',`<form class="method-form">
    <label>${editor?'应用名称':'示例目录'}<input required aria-label="${editor?'应用名称':'示例目录'}" value="${escapeHTML(value)}"></label>
    ${editor?`<label>打开方式<select>${options(['应用程序','URL 模板','可执行文件'],config.kind)}</select></label>
    <textarea placeholder="使用 {path} 表示项目路径" aria-label="打开参数">${escapeHTML(config.template||'')}</textarea>`:''}
    <small>此处使用网页示例数据，填写的路径和命令用于界面预览。</small>
    <footer><button type="button">取消</button><button class="blue">${editor?'保存':'选取'}</button></footer></form>`)
  $('button',body).onclick=()=>body.parentNode.remove()
  $('form',body).onsubmit=e=>{
    e.preventDefault()
    const v=$('input',body).value.trim()
    if (!v) return
    if (editor) {
      prefs.methods=[...new Set(old?prefs.methods.map(m=>m===old?v:m):[...prefs.methods,v])]
      if (prefs.method===old) prefs.method=v
      prefs.configs={...prefs.configs,[v]:{kind:$('select',body).value,template:$('textarea',body).value}}
    } else if (name==='browse') prefs.directory=v
    else prefs[name]=[...new Set([...prefs[name],v])]
    body.parentNode.remove()
    refreshSettings()
  }
}
async function checkUpdates() {
  const body=showWindow('update','软件更新','<p>正在检查更新…</p>')
  let result='暂时无法连接更新服务，请前往 GitHub 查看最新版本。'
  try {
    const response=await fetch('https://raw.githubusercontent.com/lidongsevenlee/seven-island/main/updater/appcast.xml',
      {cache:'no-store',signal:AbortSignal.timeout(5500)})
    if (response.ok) {
      const feed=new DOMParser().parseFromString(await response.text(),'application/xml')
      const latest=feed.querySelector('item title')?.textContent.trim()
      if (/^\d+\.\d+\.\d+$/.test(latest)) {
        result=latest.localeCompare('2.1.13',undefined,{numeric:true})>0 ? '发现新版本 '+latest : 'Seven Island 已是最新版本。'
      }
    }
  } catch { /* Keep the releases link available offline. */ }
  if (!body.isConnected) return
  body.innerHTML=`<div class="about"><img src="assets/icon.png" alt=""><b>Seven Island 2.1.13</b><p>${result}</p><a href="${$('#github').href}/releases/latest" target="_blank" rel="noopener">查看最新发布版本 ↗</a><button class="blue">完成</button></div>`
  $('button',body).onclick=()=>body.parentElement.remove()
}
applyPrefs()
