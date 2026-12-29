'use strict'

const audio = $('#audio')
const seek = $('#seek')
let play
const spectrum = $('#spectrum')
const lyrics = $('#lyrics>div')
const tracks = [
  { name:'Twilight', src:'twilight', duration:32, color:'#ffc2cf',
    lines:['云沿着山脊铺开','余晖落进了海','风把晚霞吹成帆','载着月亮朝我驶来','岸边的灯依次亮起','我们沿着潮声走','把夜色装进口袋','留一颗星给明天'] },
  { name:'First Light', src:'first-light', duration:24, color:'#a2d7ff',
    lines:['天边漾开一抹蓝','第一缕光绕过窗台','海鸥掠过白色屋顶','早班船驶向对岸','风吹醒了小岛','新的一天从这里开始'] }
]
let currentTrack = 0, peekTimer
const preview=$('.song-preview')
function previewTrack() {
  clearTimeout(peekTimer)
  preview.innerHTML=icon('Notes',13)+tracks[currentTrack].name+' - Seven Island'
  preview.hidden=false
  island.classList.toggle('inline-song',prefs.peek==='内嵌')
  island.classList.add('peeking')
  peekTimer=setTimeout(endPreview,2300)
}
function endPreview() {
  preview.hidden=true
  island.classList.remove('peeking','inline-song')
}
function renderSource() {
  const source=$('.music-source')
  const names={'网易云音乐':'云','QQ 音乐':'QQ','LX Music':'LX',Spotify:'S','YouTube Music':'▶'}
  source.innerHTML=names[prefs.source] || icon('Notes')
  source.title=prefs.source+' · 网页试听'
  source.style.background=({'网易云音乐':'#fc4545','QQ 音乐':'#25d883',Spotify:'#1ed760','YouTube Music':'#ff4040'})[prefs.source] || 'white'
  $('#music-favorite')?.classList.toggle('enabled',!!tracks[currentTrack].favorite)
  $('#music-repeat')?.classList.toggle('enabled',repeating)
  $('#music-shuffle')?.classList.toggle('enabled',shuffling)
}
let context, analyser, energy, frame
audio.volume = .55

// A blob keeps these short previews seekable on static servers without byte ranges.
async function prepareTrack(track) {
  const path = 'assets/desktop/'+track.src+'.mp3'
  if (location.protocol === 'file:') return path
  try {
    const response = await fetch(path)
    if (response.ok) return URL.createObjectURL(await response.blob())
  } catch { /* Fall back to the media element's own loader. */ }
  return path
}
function selectTrack(index) {
  currentTrack = (index+tracks.length)%tracks.length
  const track = tracks[currentTrack]
  island.classList.toggle('second',currentTrack === 1)
  island.style.setProperty('--accent',prefs.tint ? track.color : '#fff')
  if (prefs.preview && expanded.inert && audio.currentSrc) previewTrack()
  renderSource()
  $('#track-name').textContent = track.name
  $('#artist').textContent = 'Seven Island'
  audio.src = track.url || 'assets/desktop/'+track.src+'.mp3'
  seek.max = track.duration
  lyrics.innerHTML = track.lines.map(line=>`<button>${line}</button>`).join('')
  progress()
}
function progress() {
  const position = audio.currentTime
  seek.value = position
  seek.style.setProperty('--played',100*position/seek.max+'%')
  $('#progress span').textContent = '0:'+two(Math.floor(position))
  $('#progress span:last-child').textContent = '0:'+seek.max
  const line = Math.min(Math.floor(position/4),lyrics.children.length-1)
  lyrics.style.transform = `translateY(${(0.5-(line+0.5)/lyrics.children.length)*100}%)`
  for (const [i,el] of [...lyrics.children].entries()) el.classList.toggle('current',i===line)
  lyrics.style.setProperty('--word',position % 4 * 25+'%')
}
function drawSpectrum() {
  if (!audio.paused) frame = requestAnimationFrame(drawSpectrum)
  if (audio.paused || !expanded.inert && active==='music' || prefs.live) analyser?.getByteFrequencyData(energy)
  if (expanded.inert && energy && !audio.paused && prefs.live) {
    for (const [i,bar] of $$('.mini-bars i').entries()) bar.style.height=3+energy[[2,7,13,35,71][i]]/16+'px'
  }
  if (!prefs.spectrum || (!audio.paused && (expanded.inert || active!=='music'))) return
  const ctx = spectrum.getContext('2d')
  ctx.clearRect(0,0,spectrum.width,spectrum.height)
  ctx.fillStyle = prefs.colorBars ? tracks[currentTrack].color : "#ffffff"
  for (let i=0;i<30;i++) {
    const amplitude = !audio.paused && energy ? energy[Math.round(2 ** (i/4.1))]/255 : 0
    const height = 6 + 94*amplitude**1.6
    ctx.beginPath()
    ctx.roundRect(i*14+2,108-height,8,height,4)
    ctx.fill()
    if (amplitude>0) { ctx.beginPath(); ctx.arc(i*14+6,Math.max(4,94-height),3.5,0,Math.PI*2); ctx.fill() }
  }
}
function loadTrack() {
  const track = tracks[currentTrack]
  track.loading ??= prepareTrack(track).then(url => {
    track.url = url
    if (track === tracks[currentTrack] && audio.src !== url) {
      const position = audio.currentTime
      audio.src = url
      audio.currentTime = position
    }
  })
  return track.loading
}
async function startMusic() {
  try {
    if (!context && window.AudioContext && location.protocol !== 'file:') {
      context = new AudioContext()
      analyser = context.createAnalyser()
      analyser.fftSize = 512
      energy = new Uint8Array(analyser.frequencyBinCount)
      context.createMediaElementSource(audio).connect(analyser).connect(context.destination)
    }
    if (context?.state === 'suspended') await context.resume()
    await loadTrack()
    await audio.play()
  } catch (e) {
    if (e.name !== 'AbortError') toast('音频暂时无法播放，请检查浏览器的播放权限')
  }
}
function playbackChanged() {
  if (play) {
    play.title = audio.paused ? '播放':'暂停'
    play.setAttribute('aria-label',play.title)
    play.innerHTML = icon(audio.paused?'Play':'Pause')
  }
  updateActivity()
  cancelAnimationFrame(frame)
  drawSpectrum()
  updateDock()
}
function skip(step) {
  selectTrack(currentTrack+step)
  startMusic()
}
audio.ontimeupdate = progress
audio.onplay = audio.onpause = playbackChanged
let repeating=false,shuffling=false,activityTimer
const controlTypes = {previous:['上一首','Rewind'],play:['播放／暂停','Play'],next:['下一首','FastForward'],shuffle:['随机播放','Shuffle'],repeat:['循环播放','Repeat'],volume:['音量','Volume2'],favorite:['收藏','Heart'],back:['后退 15 秒','RotateCcw'],forward:['前进 15 秒','RotateCw'],none:['空插槽','Circle']}
function updateActivity() {
  clearTimeout(activityTimer)
  const show=prefs.live && !(document.fullscreenElement && prefs.fullscreen!=='从不隐藏')
  island.classList.toggle('analyzing',!!analyser && !audio.paused)
  if (show && !audio.paused) island.classList.add('live')
  else if (!show) island.classList.remove('live')
  else activityTimer=setTimeout(()=>island.classList.remove('live'),prefs.timeout*1000)
}
document.addEventListener('fullscreenchange',updateActivity)
function renderMusicSettings() {
  if (!prefs.preview) endPreview()
  island.style.setProperty('--bars',prefs.colorBars?'var(--accent)':'white')
  $('#music').classList.toggle('no-lyrics',!prefs.lyrics)
  $('#lyrics').hidden=!prefs.lyrics
  island.style.setProperty('--accent',prefs.tint?tracks[currentTrack].color:'#fff')
  island.style.setProperty('--slider',prefs.slider==='强调色'?'var(--accent-ui)':prefs.slider==='白色'?'white':'var(--accent)')
  $('#cover').style.boxShadow=prefs.light?'0 0 15px -9px '+tracks[currentTrack].color:'none'
  $('#spectrum').style.visibility=prefs.spectrum?'':'hidden'
  $('.transport').innerHTML=prefs.slots.map(key=>{
    if(key==='none') return '<span></span>'
    const [label,symbol]=controlTypes[key]
    const id=({previous:'prev-track',next:'next-track',play:'play'})[key] || 'music-'+key
    return `<button id="${id}" title="${label}" aria-label="${label}" data-control="${key}">${icon(symbol,16)}</button>`
  }).join('')
  play=$('#play')
  renderSource()
  playbackChanged()
}
audio.onended = () => skip(repeating ? 0 : shuffling ? Math.floor(Math.random()*tracks.length):1)
$('#cover').onclick=()=> audio.paused ? startMusic() : audio.pause()
$('#cover').ariaLabel='播放或暂停'
$('.transport').onclick=e=>{
  const b=e.target.closest('button')
  if (!b) return
  switch(b.dataset.control) {
    case 'previous':return skip(-1)
    case 'next':return skip(1)
    case 'play':return $('#cover').click()
    case 'back':audio.currentTime=Math.max(audio.currentTime-15,0);return
    case 'forward':audio.currentTime=Math.min(audio.currentTime+15,Number(seek.max));return
    case 'volume':
      present(b,`<input aria-label="播放器音量" type="range" value="${audio.volume*100}">`)
      $('input',popover).oninput=e=>audio.volume=Number(e.target.value)/100
      return
    case 'favorite':tracks[currentTrack].favorite=!tracks[currentTrack].favorite;break
    case 'repeat':repeating=!repeating;break
    case 'shuffle':shuffling=!shuffling;break
  }
  renderSource()
}
lyrics.onclick = e => {
  if (e.target.matches('button')) {
    audio.currentTime = [...lyrics.children].indexOf(e.target)*4
    progress()
  }
}
seek.oninput = () => { audio.currentTime = Number(seek.value); progress() }
spectrum.style.visibility = prefs.spectrum ? '' : 'hidden'
selectTrack(0)
