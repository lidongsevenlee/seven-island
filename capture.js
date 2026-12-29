'use strict'

const colorInput = $('#color')
function displayColor(value) {
  const ready=!!value
  value ||= '#65f3d0'
  colorInput.value = value
  $('.swatch').style.background=ready?value:''
  $('.swatch span').hidden=ready
  $('#hex').disabled=$('#rgb').disabled=!ready
  const rgb = value.slice(1).match(/../g).map(s=>parseInt(s,16)).join(', ')
  $('#hex').innerHTML = '<b>HEX</b>'+(ready?value.toUpperCase():'–')+icon('Copy',14)
  $('#rgb').innerHTML = '<b>RGB</b>'+(ready?rgb:'–')+icon('Copy',14)
  $('#hex').onclick = () => copyText(value.toUpperCase())
  $('#rgb').onclick = () => copyText('rgb('+rgb+')')
}
displayColor()
colorInput.oninput = () => displayColor(colorInput.value)

let renderer
function loadRenderer() {
  if (renderer) return renderer
  renderer = new Promise((resolve,reject) => {
    const script = document.createElement('script')
    script.src = 'assets/vendor/html2canvas-pro.min.js'
    script.onload = () => resolve(window.html2canvas)
    script.onerror = () => { renderer = null; reject(new Error('renderer')) }
    document.head.append(script)
  })
  return renderer
}

// Capture the rendered demo desktop at CSS pixel coordinates.
async function beginCapture(mode) {
  if (desktop.classList.contains('capturing')) return
  const sampling = mode === 'sample'
  $('#toast').hidden=true
  const wasPinned = pinned
  closePanel()
  desktop.classList.add('capturing')
  const layer = document.createElement('div')
  layer.id = 'capture-layer'
  layer.innerHTML = `<div id="selection" hidden></div><div id="sample-label" hidden><canvas width="13" height="13"></canvas><i></i><span></span></div>
    <div id="capture-tip">正在准备桌面…</div><button id="capture-close" aria-label="取消">${icon('X')}</button>`
  desktop.append(layer)
  const tip = $('#capture-tip')
  const selection = $('#selection')
  const label = $('#sample-label')
  const end = () => {
    if (!layer.isConnected) return
    layer.remove()
    desktop.classList.remove('capturing')
    window.removeEventListener('keydown',onKey)
    window.removeEventListener('resize',end)
    if (sampling || wasPinned) openPanel(sampling ? 'tools' : active)
    if (wasPinned) setPin(true)
  }
  let keyHandler
  function onKey(e) {
    if (e.isComposing) return
    if (keyHandler) keyHandler(e)
    else if (e.key==='Escape') end()
  }
  window.addEventListener('keydown',onKey)
  window.addEventListener('resize',end)
  $('#capture-close').onclick = end
  try {
    const [render] = await Promise.all([loadRenderer(),new Promise(r=>setTimeout(r,410)),document.fonts.ready])
    if (!layer.isConnected) return
    const canvas = await render(desktop,{
      scale:1, logging:false, backgroundColor:'#143067',
      ignoreElements: node=>node.tagName==='NOSCRIPT' || [layer.id,'toast','hud'].includes(node.id) || (prefs.hideRecording && node.id==='island'),
      onclone: doc=>{
        const style=doc.createElement('style')
        style.textContent='*,*:before,*:after{animation:none!important;transition:none!important}'
        doc.head.append(style)
        // Use the web switch appearance in the snapshot.
        for (const input of doc.querySelectorAll('.pref-row [role=switch]')) {
          const pill=doc.createElement('span')
          pill.style.cssText='display:block;flex:none;width:36px;height:16px;border-radius:16px;padding:1px;background:'+(input.checked?'var(--accent-ui)':'#8883')
          const thumb=doc.createElement('span')
          thumb.style.cssText='display:block;width:21px;height:14px;border-radius:14px;background:white;margin-left:'+(input.checked?'13px':'0')
          pill.append(thumb)
          input.replaceWith(pill)
        }
        // Match object-fit even in renderers that stretch images to the layout box.
        const image = doc.getElementById('wallpaper')
        const factor = Math.max(innerWidth/image.naturalWidth,innerHeight/image.naturalHeight)
        const width = image.naturalWidth*factor, height = image.naturalHeight*factor
        Object.assign(image.style,{width:width+'px',height:height+'px',left:(innerWidth-width)/2+'px',top:(innerHeight-height)/2+'px'})
      }
    })
    if (!layer.isConnected) return
    const ctx = canvas.getContext('2d',{willReadFrequently:true})
    tip.textContent = sampling ? '点击桌面取色 · Esc 退出':'拖动框选截图区域 · Esc 退出'
    if (sampling) {
      const colorAt = e => '#'+[...ctx.getImageData(e.clientX,e.clientY,1,1).data].slice(0,3)
        .map(c=>c.toString(16).padStart(2,'0')).join('').toUpperCase()
      layer.onpointermove = e => {
        const color = colorAt(e)
        label.hidden = false
        const zoom = $('canvas',label).getContext('2d')
        zoom.drawImage(canvas,Math.round(e.clientX)-6,Math.round(e.clientY)-6,13,13,0,0,13,13)
        label.style.left = clamp(e.clientX+14,0,innerWidth-130)+'px'
        label.style.top = (e.clientY > innerHeight-166 ? e.clientY-163 : e.clientY+14)+'px'
        $('i',label).style.background = color
        $('span',label).textContent = color
      }
      layer.onclick = e => {
        if (e.target !== layer) return
        const color = colorAt(e)
        displayColor(color)
        copyText(color)
        end()
      }
      return
    }
    const fullArea = {left:0,top:0,width:canvas.width,height:canvas.height}
    const windows = $$('.window:not([hidden]),.float-shot').sort((a,b)=>+b.style.zIndex - +a.style.zIndex)
      .map(win=>win.getBoundingClientRect())
    let from, rect
    const choose = area => {
      if (!area) return
      rect = {left:Math.round(area.left),top:Math.round(area.top),width:Math.round(area.width),height:Math.round(area.height)}
      selection.hidden = tip.hidden = $('#capture-close').hidden = true
      layer.onpointerdown = layer.onpointermove = layer.onpointerup = null
      keyHandler = annotate(canvas,layer,rect,end,windows[0])
    }
    const at = e=>windows.find(r=>r.left<=e.clientX && r.right>e.clientX && r.top<=e.clientY && r.bottom>e.clientY)
    keyHandler = e=>{
      if (e.key==='Escape') end()
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase()==='a') {
        e.preventDefault()
        choose(e.shiftKey ? windows[0] || fullArea : fullArea)
      }
    }
    layer.onpointerdown = e => {
      if (e.target !== layer || e.button!==0) return
      from = {x:e.clientX,y:e.clientY}
      layer.setPointerCapture(e.pointerId)
      tip.hidden = true
      layer.onpointermove(e)
    }
    layer.onpointermove = e => {
      const x = clamp(e.clientX,0,innerWidth), y = clamp(e.clientY,0,innerHeight)
      rect = from ? {left:Math.min(from.x,x),top:Math.min(from.y,y),width:Math.abs(x-from.x),height:Math.abs(y-from.y)} : at(e)
      selection.hidden = !rect
      if (rect) outline(selection,rect)
    }
    layer.onpointerup = e => {
      if (!from) return
      layer.onpointermove(e)
      from = null
      if (rect.width<5 || rect.height<5) {
        selection.hidden = true
        tip.hidden = false
        return choose(at(e))
      }
      choose(rect)
    }
  } catch (error) {
    end()
    toast('桌面截图加载失败，请通过本机预览网址重试')
    console.error(error)
  }
}

function outline(el,r) {
  for (const key of ['left','top','width','height']) el.style[key] = r[key]+'px'
  el.dataset.size = Math.round(r.width)+' × '+Math.round(r.height)+' pt'
  el.classList.toggle('at-top',r.top<29)
}
const shotTools = {
  selection:['选择与移动','MousePointer2'], rectangle:['矩形','ShapeRect'], ellipse:['椭圆','Oval'],
  arrow:['箭头','ArrowUpRight'], line:['直线','Diagonal'], polyline:['折线','Spline'],
  pencil:['铅笔','Pencil'], marker:['荧光笔','Highlighter'], mosaic:['马赛克','Tile'],
  blur:['高斯模糊','Droplet'], text:['文本标注','Type'], eraser:['橡皮擦','Eraser']
}
const variants = [['selection'],['rectangle','ellipse'],['arrow','line','polyline'],['pencil'],['marker'],['mosaic','blur'],['text'],['eraser']]
const palette = {红色:'#ef384d',橙色:'#ff9500',黄色:'#ffcc00',绿色:'#34c759',蓝色:'#007aff',紫色:'#af29c7',白色:'#ffffff',黑色:'#000000'}
const brushTools = ['marker','mosaic','blur','eraser']
function outputShot(canvas,action) {
  if (action==='save') {
    const download = document.createElement('a')
    download.href = canvas.toDataURL()
    download.download = 'Seven-Island.png'
    download.click()
  } else {
    const png = new Promise(resolve=>canvas.toBlob(resolve))
    png.then(blob=>storeImage(blob,'Seven-Island.png'))
    try {
      navigator.clipboard.write([new ClipboardItem({'image/png':png})])
        .then(()=>toast('已复制截图'),()=>toast('截图已保存到岛内剪贴板'))
    } catch { toast('截图已保存到岛内剪贴板') }
  }
}

function annotate(image,layer,rect,end,frontWindow) {
  const frame = document.createElement('div')
  frame.className = 'capture-frame'
  frame.innerHTML = '<canvas></canvas><div class="mark-border" hidden></div><span class="zoom-badge" hidden></span>'
  const canvas = $('canvas',frame), ctx = canvas.getContext('2d')
  const border = $('.mark-border',frame)
  const toolbar = document.createElement('div')
  toolbar.className = 'capture-actions'
  toolbar.id = 'capture-actions'
  layer.append(frame,toolbar)
  const handles = ['nw','n','ne','e','se','s','sw','w']
  for (const el of [frame,border]) {
    for (const dir of handles) {
      const knob = document.createElement('i')
      knob.dataset.handle=dir
      knob.style.cssText='left:'+(dir.includes('w')?0:dir.includes('e')?100:50)+'%;top:'+(dir.includes('n')?0:dir.includes('s')?100:50)+'%;cursor:'+dir+'-resize'
      el.append(knob)
    }
  }
  let tool, selected, marks=[], undo=[], redo=[], draft, editor, floating=false, zoom=1, badgeTimer
  const style = {size:1,color:palette.红色,area:false}
  const effects = {}
  function effect(name) {
    if (!effects[name]) {
      const buffer = document.createElement('canvas')
      const pixel = name==='mosaic' ? 10 : 1
      buffer.width = Math.ceil(image.width/pixel)
      buffer.height = Math.ceil(image.height/pixel)
      const b = buffer.getContext('2d')
      if (name==='blur') b.filter='blur(8px)'
      b.drawImage(image,0,0,buffer.width,buffer.height)
      const result = document.createElement('canvas')
      result.width=image.width
      result.height=image.height
      const target=result.getContext('2d')
      target.imageSmoothingEnabled=false
      target.drawImage(buffer,0,0,image.width,image.height)
      effects[name]=result
    }
    return effects[name]
  }
  const textSize = a=>[14,20,30][a.size]*(a.scale || 1)
  const font = a=>'600 '+textSize(a)+'px -apple-system, BlinkMacSystemFont, sans-serif'
  function bounds(mark) {
    let left=Infinity,top=Infinity,right=-Infinity,bottom=-Infinity
    for (const p of mark.points) {
      left=Math.min(left,p.x); top=Math.min(top,p.y)
      right=Math.max(right,p.x); bottom=Math.max(bottom,p.y)
    }
    if (mark.text) {
      ctx.font=font(mark)
      const lines=mark.text.split('\n')
      bottom=top+lines.length*textSize(mark)*1.22
      right=left+Math.max(...lines.map(line=>ctx.measureText(line).width))
    }
    return {left,top,width:right-left,height:bottom-top}
  }
  function draw(mark) {
    const {points,tool:t,size,area,color} = mark
    const start=points[0], last=points.at(-1)
    const weight=[2,4,8][size]
    const {left,top,width,height}=bounds(mark)
    ctx.save()
    ctx.lineCap=ctx.lineJoin='round'
    ctx.strokeStyle=ctx.fillStyle=color
    ctx.lineWidth=weight
    ctx.beginPath()
    if (t==='text') {
      ctx.font=font(mark)
      ctx.textBaseline='top'
      mark.text.split('\n').forEach((line,i)=>ctx.fillText(line,left,top+i*textSize(mark)*1.22))
    } else if (t==='rectangle') ctx.strokeRect(left,top,width,height)
    else if (t==='ellipse') {
      ctx.ellipse(left+width/2,top+height/2,width/2,height/2,0,0,Math.PI*2)
      ctx.stroke()
    } else {
      if (t==='marker') {ctx.globalAlpha=.36;ctx.lineWidth=weight*4}
      if (['mosaic','blur','eraser'].includes(t)) {
        const pattern=ctx.createPattern(t==='eraser'?image:effect(t),'no-repeat')
        pattern.setTransform(new DOMMatrix().translate(-rect.left,-rect.top))
        ctx.strokeStyle=ctx.fillStyle=pattern
        ctx.lineWidth=weight*7
      }
      if (area) ctx.fillRect(left,top,width,height)
      else {
        ctx.moveTo(start.x,start.y)
        for (const p of points.slice(1)) ctx.lineTo(p.x,p.y)
        ctx.stroke()
        if (t==='arrow') {
          ctx.translate(last.x,last.y)
          ctx.rotate(Math.atan2(last.y-start.y,last.x-start.x))
          const length=Math.min(Math.hypot(width,height),Math.max(10,4*weight))
          ctx.beginPath()
          ctx.moveTo(0,0);ctx.lineTo(-length,length*.45);ctx.lineTo(-length,-length*.45)
          ctx.fill()
        }
      }
    }
    ctx.restore()
  }
  function paint() {
    ctx.drawImage(image,-rect.left,-rect.top)
    for (const a of marks) draw(a)
    if (draft) draw(draft)
    border.hidden=!selected
    if (selected) {
      const b=bounds(selected)
      for (const key in b) b[key]*=zoom
      outline(border,b)
    }
  }
  function placeToolbar() {
    const {left,top,width,height}=frame.getBoundingClientRect()
    const y = top+height+7
    toolbar.style.left = clamp(left+width-toolbar.offsetWidth,3,innerWidth-toolbar.offsetWidth-3)+'px'
    toolbar.style.top = (y+toolbar.offsetHeight<innerHeight ? y : top>toolbar.offsetHeight+9 ? top-toolbar.offsetHeight-7 : innerHeight-toolbar.offsetHeight-7)+'px'
  }
  function layout() {
    if (!floating) {
      outline(frame,rect)
      canvas.width=rect.width
      canvas.height=rect.height
    }
    paint()
    placeToolbar()
  }
  function controls() {
    const button=(id,active=false)=>rowButton(...shotTools[id],id).replace('<button','<button aria-pressed="'+active+'"')
    const divider='<i></i>'
    const tools=variants.map(group=>group.includes(tool)?button(tool,true):button(group[0])).join('')
    let options=''
    if (tool==='selection') options=rowButton('删除标注','Trash2','delete')
    else if (tool) {
      const group=variants.find(v=>v.includes(tool))
      if (group.length>1) options+=group.map(k=>button(k,k===tool)).join('')+divider
      const brush=brushTools.includes(tool)
      if (brush) options+=rowButton('笔刷','Paintbrush','brush')+rowButton('矩形区域','SquareDashed','area')+divider
      if (!(brush && style.area)) options+=['小','中','大'].map((label,i)=>'<button title="'+label+'" aria-label="'+label+'" data-size="'+i+'" aria-pressed="'+(style.size===i)+'" style="font-size:'+(8+3*i)+'px">'+(tool==='text'?'T':'●')+'</button>').join('')
      if (!['eraser','mosaic','blur'].includes(tool)) options+=divider+Object.entries(palette).map(([label,c])=>
        '<button title="'+label+'" aria-label="'+label+'" data-color="'+c+'" aria-pressed="'+(c===style.color)+'" style="background:'+c+'"></button>').join('')
    }
    toolbar.innerHTML='<div>'+tools+divider+rowButton('撤销','Undo2','undo')+rowButton('重做','Redo2','redo')+divider+
      rowButton(floating?'隐藏工具条':'取消截图','X','cancel')+(floating?'':rowButton('悬浮','Pin','float'))+
      rowButton('保存','ArrowDownToLine','save')+rowButton('复制','Copy','copy')+'</div>'+(tool?'<div class="options">'+options+'</div>':'')
    $('[data-action=undo]',toolbar).disabled=!undo.length
    $('[data-action=redo]',toolbar).disabled=!redo.length
    if (tool==='selection') $('[data-action=delete]',toolbar).disabled=!selected
    $('[data-action='+(style.area?'area':'brush')+']',toolbar)?.setAttribute('aria-pressed',true)
    frame.style.cursor=tool==='text'?'text':tool==='selection'?'default':tool?'crosshair':'move'
    placeToolbar()
  }
  function checkpoint() {
    if (undo.length>60) undo.shift()
    undo.push(structuredClone(marks))
    redo=[]
  }
  function commit() {
    if (draft?.points.length>1) {
      checkpoint()
      marks.push(draft)
    }
    draft=null
    controls()
    paint()
  }
  function action(id,alternate=false) {
    editor?.blur()
    if (draft) commit()
    if (id==='undo' || id==='redo') {
      const [from,to]=id==='undo'?[undo,redo]:[redo,undo]
      if (from.length) { to.push(marks); marks=from.pop() }
    } else if (id==='delete' && selected) {
      checkpoint()
      marks=marks.filter(a=>a!==selected)
    } else if (id==='cancel') {
      if (!floating) return end()
      toolbar.hidden=true
      tool=null
    } else if (id==='save' || id==='copy') {
      outputShot(canvas,id)
      if (!floating) end()
      return
    } else if (id==='float') {
      tool=null
      pinImage()
    } else if (id==='brush'||id==='area') style.area=id==='area'
    else if (shotTools[id]) tool=tool===id && !alternate?null:id
    selected=null
    controls()
    paint()
  }
  toolbar.onpointerdown=e=>e.preventDefault()
  toolbar.onclick=e=>{
    const btn=e.target.closest('button')
    if (!btn) return
    const {size,color,action:id}=btn.dataset
    if (id) return action(id,!!btn.closest('.options'))
    if (color) style.color=color
    if (size!=null) style.size=Number(size)
    if (editor) {
      editor.style.color=style.color
      editor.style.font=font(style)
      editor.oninput()
    }
    controls()
    paint()
  }
  function addText(p) {
    const field = document.createElement('textarea')
    editor=field
    field.setAttribute('aria-label','标注文字')
    field.style.cssText='left:'+p.x*zoom+'px;top:'+p.y*zoom+'px;font:'+font(style)+';color:'+style.color+';transform:scale('+zoom+')'
    frame.append(field)
    field.oninput=()=>{
      ctx.font=font(style)
      const lines=field.value.split('\n')
      field.style.width=Math.max(38,...lines.map(s=>ctx.measureText(s).width+12))+'px'
      field.style.height=lines.length*textSize(style)*1.22+4+'px'
    }
    field.oninput()
    field.onblur=()=>{
      if (field.value.trim()) {
        draft={...style,tool:'text',points:[p,p],text:field.value}
        commit()
      }
      field.remove()
      editor=null
    }
    field.focus()
  }
  const point=e=>({x:(e.clientX-frame.offsetLeft)/zoom,y:(e.clientY-frame.offsetTop)/zoom})
  function resize(original,handle,dx,dy,maxX,maxY) {
    const {left,top,width,height}=original
    const l=handle.includes('w')?clamp(left+dx,0,left+width-4):left
    const t=handle.includes('n')?clamp(top+dy,0,top+height-4):top
    return {left:l,top:t,width:(handle.includes('e')?clamp(left+width+dx,l+4,maxX):left+width)-l,
      height:(handle.includes('s')?clamp(top+height+dy,t+4,maxY):top+height)-t}
  }
  function hit(mark,p) {
    const r=bounds(mark)
    return p.x>=r.left-5 && p.x<=r.left+r.width+5 && p.y>=r.top-5 && p.y<=r.top+r.height+5
  }
  function drag(e,move,finish) {
    frame.setPointerCapture(e.pointerId)
    frame.onpointermove=evt=>move((evt.clientX-e.clientX)/zoom,(evt.clientY-e.clientY)/zoom,evt)
    frame.onlostpointercapture=()=>{
      frame.onpointermove=frame.onlostpointercapture=null
      finish?.()
    }
  }
  frame.onpointerdown=e=>{
    if (e.button!==0 || e.target===editor) return
    if (editor) return editor.blur()
    e.preventDefault()
    if (floating) frame.focus({preventScroll:true})
    const p=point(e)
    const handle=e.target.dataset.handle
    const original={...rect}
    if (tool==='selection') {
      if (!handle) selected=marks.findLast(m=>hit(m,p))
      controls()
      paint()
      if (!selected) return
      const b=bounds(selected), saved=structuredClone(selected)
      let moved=false
      drag(e,(dx,dy)=>{
        if (!moved) checkpoint()
        moved=true
        const next=handle?resize(b,handle,dx,dy,canvas.width,canvas.height):{...b,left:b.left+dx,top:b.top+dy}
        const sx=b.width?next.width/b.width:1, sy=b.height?next.height/b.height:1
        selected.points=saved.points.map(q=>({x:next.left+(q.x-b.left)*sx,y:next.top+(q.y-b.top)*sy}))
        if (saved.text) selected.scale=(saved.scale||1)*(sx===1?sy:sx)
        paint()
      },controls)
    } else if (!floating && (handle || !tool)) {
      drag(e,(dx,dy)=>{
        rect=handle?resize(original,handle,dx,dy,image.width,image.height):
          {...original,left:clamp(original.left+dx,0,image.width-original.width),top:clamp(original.top+dy,0,image.height-original.height)}
        for (const k in rect) rect[k]=Math.round(rect[k])
        layout()
      })
    } else if (!tool) {
      const left=frame.offsetLeft,top=frame.offsetTop
      drag(e,(dx,dy)=>{
        frame.style.left=clamp(left+dx*zoom,24-frame.offsetWidth,innerWidth-24)+'px'
        frame.style.top=clamp(top+dy*zoom,15-frame.offsetHeight,innerHeight-15)+'px'
        placeToolbar()
      })
    } else if (tool==='text') addText(p)
    else if (tool==='polyline') {
      if (draft) draft.points.push(p)
      else draft={...style,tool,area:false,points:[p]}
      paint()
    } else {
      draft={...style,tool,area:brushTools.includes(tool)&&style.area,points:[p,p]}
      drag(e,(_,__,evt)=>{
        if (!draft) return
        if (tool==='pencil' || brushTools.includes(tool) && !draft.area) draft.points.push(point(evt))
        else draft.points[1]=point(evt)
        paint()
      },commit)
    }
  }
  frame.ondblclick=()=>{
    if (tool==='polyline') commit()
    else if (!tool) floating ? destroy() : action('copy')
  }
  function keys(e) {
    if (e.isComposing) return
    const cmd=e.metaKey || e.ctrlKey
    const k=e.key.toLowerCase()
    if (editor) {
      if (k==='escape') {editor.value='';editor.blur()}
      else if (k==='enter'&&cmd) editor.blur()
      else return
    } else if (k==='escape') {
      if (selected) { selected=null; controls(); paint() }
      else action('cancel')
    } else if (k==='enter') draft?.tool==='polyline'?commit():action('copy')
    else if (k==='tab' && tool) {
      const group=variants.find(v=>v.includes(tool))
      action(group[(group.indexOf(tool)+1)%group.length],true)
    } else if (selected && ['delete','backspace'].includes(k)) action('delete')
    else if (cmd && k==='a' && !floating) {
      const r=e.shiftKey && frontWindow || {left:0,top:0,width:image.width,height:image.height}
      for (const key in rect) rect[key]=Math.round(r[key])
      layout()
    } else if (cmd && k==='t' && !floating) action('float')
    else if (cmd && ['z','y','s','c'].includes(k)) action(({z:e.shiftKey?'redo':'undo',y:'redo',s:'save',c:'copy'})[k])
    else if (!floating && k.startsWith('arrow') && tool!=='selection') {
      rect.left=clamp(rect.left+(k==='arrowright')-(k==='arrowleft'),0,image.width-rect.width)
      rect.top=clamp(rect.top+(k==='arrowdown')-(k==='arrowup'),0,image.height-rect.height)
      layout()
    } else return
    e.stopPropagation()
    e.preventDefault()
  }
  function setZoom(scale) {
    zoom=clamp(scale,.1,4)
    const width=canvas.width*zoom, height=canvas.height*zoom
    outline(frame,{left:frame.offsetLeft+(frame.offsetWidth-width)/2,top:frame.offsetTop+(frame.offsetHeight-height)/2,width,height})
    const badge=$('.zoom-badge',frame)
    badge.textContent=Math.round(zoom*100)+'%'
    badge.hidden=false
    clearTimeout(badgeTimer)
    badgeTimer=setTimeout(()=>badge.hidden=true,850)
    layout()
  }
  function destroy() {
    toolbar.remove()
    frame.remove()
    closeMenu()
    window.removeEventListener('resize',placeToolbar)
  }
  function pinImage() {
    floating=true
    frame.className='float-shot'
    frame.tabIndex=-1
    toolbar.removeAttribute('id')
    toolbar.hidden=true
    desktop.append(frame,toolbar)
    end()
    frame.focus({preventScroll:true})
    frame.onkeydown=keys
    frame.addEventListener('dismiss',destroy)
    frame.onwheel=e=>{
      e.preventDefault()
      setZoom(zoom*(e.deltaY>0?1/1.05:1.05))
    }
    window.addEventListener('resize',placeToolbar)
    frame.oncontextmenu=e=>{
      e.preventDefault()
      closeMenu()
      frame.focus({preventScroll:true})
      popup.hidden=false
      popup.dataset.menu='shot'
      const entries={copy:'复制',save:'保存',destroy:'销毁',toolbar:toolbar.hidden?'显示工具条':'隐藏工具条',zoom:'缩放'}
      const fill=choices=>{
        popup.innerHTML=Object.entries(choices).map(([id,label])=>'<button data-action="'+id+'">'+label+'</button>').join('')
        popup.style.left=clamp(e.clientX,4,innerWidth-popup.offsetWidth-4)+'px'
        popup.style.top=clamp(e.clientY,4,innerHeight-popup.offsetHeight-4)+'px'
      }
      fill(entries)
      popup.onclick=evt=>{
        const id=evt.target.closest('button')?.dataset.action
        if (!id) return
        if (id==='zoom') return fill({in:'放大',out:'缩小',...Object.fromEntries([10,25,50,75,100,125,150,200,300,400].map(z=>['z'+z,z+'%']))})
        closeMenu()
        if (id==='destroy') return destroy()
        if (id==='toolbar' && toolbar.hidden) {toolbar.hidden=false;controls()}
        else if (id==='toolbar') action('cancel')
        else if (id==='copy'||id==='save') action(id)
        else setZoom(id==='in'?zoom*1.2:id==='out'?zoom/1.2:Number(id.slice(1))/100)
        frame.focus({preventScroll:true})
      }
    }
  }
  layout()
  controls()
  return keys
}
