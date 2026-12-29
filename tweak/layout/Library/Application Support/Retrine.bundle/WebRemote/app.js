'use strict';
const el = id => document.getElementById(id);
const player = document.querySelector('main');
const progress = el('progress'), volume = el('volume');
let stream, retry, frame, state, received, active = -1, rows = [], delay = 1000;
let lyricsKey, queueKey, scrubbing = false, adjusting = false;

function status(text, live = false) {
  el('status').textContent = text;
  el('status').classList.toggle('live', live);
}

function disconnect() {
  clearTimeout(retry);
  stream?.close();
  stream = null;
  cancelAnimationFrame(frame);
}

function locked() {
  disconnect();
  player.hidden = el('logout').hidden = true;
  el('lock').hidden = false;
  el('code').value = '';
  status('Locked');
}

function reconnect() {
  disconnect();
  status('Reconnecting…');
  retry = setTimeout(connect, delay);
  delay = Math.min(30000, delay * 2);
}

async function connect() {
  disconnect();
  try {
    const result = await fetch('/api/state', {cache: 'no-store'});
    if (result.status === 401) return locked();
    if (!result.ok) return reconnect();
    update(await result.json());
    stream = new EventSource('/api/events');
    stream.addEventListener('state', event => {
      delay = 1000;
      status('Live', true);
      update(JSON.parse(event.data));
    });
    stream.onerror = reconnect;
  } catch {
    reconnect();
  }
}

function post(path, body) {
  return fetch('/api/' + path, {
    method: 'POST', headers: {'Content-Type':'application/json', 'X-Retrine-Remote':'1'},
    body: JSON.stringify(body)
  });
}

el('lock').onsubmit = async event => {
  event.preventDefault();
  el('unlock').disabled = true;
  el('error').textContent = '';
  try {
    const result = await post('auth', {passcode: el('code').value});
    if (result.ok) {
      el('code').value = '';
      await connect();
    } else el('error').textContent = result.status === 429
      ? `Too many attempts. Try again in ${result.headers.get('Retry-After')} seconds.` : 'Incorrect passcode.';
  } catch {
    el('error').textContent = 'Cannot reach your phone.';
  } finally {
    el('unlock').disabled = false;
  }
};

el('logout').onclick = async () => {
  disconnect();
  try {
    const result = await post('logout', {});
    if (result.ok || result.status === 401) return locked();
  } catch {}
  el('notice').textContent = 'Could not sign out. Try again.';
  reconnect();
};

async function control(action, data = {}) {
  el('notice').textContent = '';
  try {
    const result = await post('control', {action, ...data});
    if (result.status === 401) locked();
    else if (!result.ok) el('notice').textContent = 'Unavailable. Check playback on your phone.';
  } catch {
    el('notice').textContent = 'Command not confirmed.';
  }
}

for (const action of ['previous','next','toggle']) el(action).onclick = () => control(action);
for (const step of ['up','down']) el(step).onclick = () => control('volume', {step});
progress.oninput = () => { scrubbing = true; el('elapsed').textContent = time(+progress.value); };
progress.onchange = () => { scrubbing = false; control('seek', {positionMs:+progress.value}); };
volume.oninput = () => { adjusting = true; };
volume.onchange = () => { adjusting = false; control('volume', {level:+volume.value}); };
progress.onpointercancel = volume.onpointercancel = () => { scrubbing = adjusting = false; };
for (const id of ['lines','upcoming']) el(id).onclick = () => {
  el('lyrics').hidden = id !== 'lines';
  el('queue').hidden = id !== 'upcoming';
  for (const tab of ['lines','upcoming']) el(tab).setAttribute('aria-pressed', String(id === tab));
  if (id === 'lines') scrollLine();
};

function picture(image, source) {
  const hosts = ['i.scdn.co','mosaic.scdn.co','image-cdn-ak.spotifycdn.com','image-cdn-fa.spotifycdn.com'];
  if (source) {
    const url = new URL(source, location.href);
    if (source === '/api/artwork' || (url.protocol === 'https:' && hosts.includes(url.host) && !url.username && !url.password)) {
      if (image.src !== url.href) image.src = url.href;
      image.hidden = false;
      return;
    }
  }
  image.hidden = true;
  image.removeAttribute('src');
}

function append(parent, tag, text = '') {
  const node = document.createElement(tag);
  node.textContent = text;
  parent.append(node);
  return node;
}

function renderQueue(queue) {
  const list = el('queue');
  list.textContent = queue.length ? '' : 'No upcoming tracks';
  for (const track of queue) {
    const row = append(list, 'button');
    row.className = 'item';
    picture(append(row, 'img'), track.artwork);
    append(append(row, 'span', track.title), 'small', [track.artist, track.album].filter(Boolean).join(' · '));
    row.onclick = () => control('playQueue', {index:track.index, uid:track.uid, uri:track.uri});
  }
}

function renderLyrics(lyrics) {
  const list = el('lyrics');
  list.textContent = lyrics.lines.length ? '' : 'No lyrics available';
  active = -1;
  rows = lyrics.lines.map(line => {
    const row = append(list, 'button');
    row.className = 'line ' + (line.align === 'trailing' ? 'trailing' : 'leading');
    const words = [];
    if (line.timing === 'words' && line.words.length) {
      line.words.forEach((word, index) => {
        if (index && !word.joined) row.append(' ');
        words.push(append(row, 'span', word.text));
      });
    } else row.textContent = line.text;
    for (const sub of [line.backing?.text, line.pronunciation, line.translation]) if (sub) append(row, 'small', sub);
    row.onclick = () => control('seek', {positionMs:line.start + state.lyrics.delayMs});
    return {line, row, words};
  });
}

function time(ms) {
  const seconds = Math.floor(ms / 1000);
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2,'0')}`;
}

function scrollLine() {
  if (active < 0 || el('lyrics').hidden) return;
  const list = el('lyrics'), target = rows[active].row;
  list.scrollTo({
    top:list.scrollTop + target.getBoundingClientRect().top - list.getBoundingClientRect().top - list.clientHeight * .28,
    behavior:matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth'
  });
}

function draw() {
  const playing = state.isPlaying && !state.isPaused && !state.isLoading;
  const offset = playing ? (performance.now() - received) * state.playbackSpeed : 0;
  const position = Math.min(state.durationMs, state.positionMs + offset);
  if (!scrubbing) {
    progress.value = position;
    el('elapsed').textContent = time(position);
  }
  const ms = position - state.lyrics.delayMs;
  let current = -1;
  if (state.lyrics.timing !== 'none') {
    for (let i = 0; i < rows.length && rows[i].line.start <= ms; i++) {
      if (rows[i].line.timing !== 'none') current = i;
    }
  }
  if (current !== active) {
    rows[active]?.row.classList.remove('active');
    active = current;
    rows[active]?.row.classList.add('active');
    scrollLine();
  }
  if (active >= 0) {
    const {line, words} = rows[active];
    words.forEach((word, i) => word.classList.toggle('sung', line.words[i].start <= ms));
  }
  if (playing && position < state.durationMs) frame = requestAnimationFrame(draw);
}

function update(next) {
  state = next;
  received = performance.now();
  player.hidden = false;
  el('lock').hidden = true;
  el('logout').hidden = !state.requiresPasscode;
  const {track, restrictions} = state;
  picture(el('cover'), track.artwork);
  el('title').textContent = track.title || 'Nothing playing';
  el('artist').textContent = [track.artist, track.album].filter(Boolean).join(' · ');
  const playing = state.isPlaying && !state.isPaused;
  el('toggle').classList.toggle('playing', playing);
  el('toggle').setAttribute('aria-label', playing ? 'Pause' : 'Play');
  el('toggle').disabled = playing ? restrictions.pause : restrictions.play;
  for (const id of ['previous','next']) el(id).disabled = restrictions[id];
  if (!adjusting) volume.value = state.volume;
  progress.max = state.durationMs;
  progress.disabled = restrictions.seek || !state.durationMs;
  el('duration').textContent = time(state.durationMs);
  const queue = JSON.stringify(state.queue), lyrics = JSON.stringify(state.lyrics);
  if (queue !== queueKey) { renderQueue(state.queue); queueKey = queue; }
  if (lyrics !== lyricsKey) { renderLyrics(state.lyrics); lyricsKey = lyrics; }
  for (const row of el('queue').children) row.disabled = restrictions.playQueue;
  for (const {row, line} of rows) row.disabled = restrictions.seek || line.timing === 'none';
  cancelAnimationFrame(frame);
  draw();
}

connect();
