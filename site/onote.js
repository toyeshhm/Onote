const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
const folio = document.querySelector('.folio'), leaves = [...folio.querySelectorAll('.leaf')];
leaves.forEach((leaf, i) => leaf.querySelector('button').addEventListener('click', () => {
  leaves.forEach((other) => { const open = other === leaf; other.classList.toggle('open', open); other.querySelector('button').setAttribute('aria-expanded', String(open)); });
  folio.style.setProperty('--open', i); if (innerWidth <= 760) folio.scrollIntoView({ behavior: calm ? 'auto' : 'smooth' });
}));
if (!calm && matchMedia('(hover: hover)').matches) folio.addEventListener('pointermove', (e) => folio.style.setProperty('--px', ((e.clientX / innerWidth - 0.5) * 2).toFixed(3)));

// one lecture, driven by the scroll bar
const lecture = document.querySelector('.lecture'), stage = lecture.querySelector('.stage'), heard = lecture.querySelector('.heard'), intake = lecture.querySelector('.intake'), place = lecture.querySelector('.place'), sheet = lecture.querySelector('.sheet');
const titles = [...lecture.querySelectorAll('.says h2')], lines = [...sheet.querySelectorAll('.line')], spines = lecture.querySelector('.spines'), home = spines.querySelector('.home');
const clock = lecture.querySelector('time'), tape = lecture.querySelector('canvas'), ink = tape.getContext('2d');
for (const del of heard.querySelectorAll('del')) { const fix = document.createElement('span'), ins = del.nextElementSibling; fix.className = 'fix'; del.before(fix); fix.append(del, ins); }
for (const node of [...heard.childNodes]) if (node.nodeType === 3) node.replaceWith(...node.data.split(/(?<=\s)/u).map((word) => Object.assign(document.createElement('span'), { textContent: word })));
const words = [...heard.children];
const part = (p, a, b) => Math.min(1, Math.max(0, (p - a) / (b - a))), ease = (u) => u * u * (3 - 2 * u);
const level = (i) => 0.16 + 0.84 * Math.abs(Math.sin(i * 1.7) * Math.sin(i * 0.37 + 1) * Math.cos(i * 0.113));
const held = new URLSearchParams(location.search).get('p');
let now = 0, last = 0, queued = false;
const queue = () => { if (!queued) { queued = true; requestAnimationFrame(tick); } };
function tick(t) {
  queued = false;
  const dt = Math.min(0.05, (t - last) / 1000 || 0.016), box = lecture.getBoundingClientRect(); last = t;
  const goal = held !== null ? +held : Math.min(1, Math.max(0, -box.top / (box.height - innerHeight)));
  now = calm || held !== null ? goal : goal + (now - goal) * Math.exp(-10 * dt); if (Math.abs(goal - now) < 0.0004) now = goal;
  draw(now); if (now !== goal) queue();
}
function draw(p) {
  const rec = part(p, 0.02, 0.32), again = part(p, 0.34, 0.46), write = part(p, 0.47, 0.7), file = ease(part(p, 0.76, 0.93));
  const step = p < 0.34 ? 0 : p < 0.47 ? 1 : p < 0.75 ? 2 : 3; titles.forEach((el, i) => el.classList.toggle('on', i === step));
  words.forEach((el, i) => el.classList.toggle('in', i < rec * words.length)); stage.classList.toggle('again', again > 0.45);
  const s = Math.round(rec * 74 * 60); clock.textContent = `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
  const r = Math.min(devicePixelRatio, 2), w = tape.clientWidth, h = tape.clientHeight, n = Math.floor(w / 6); if (tape.width !== w * r) { tape.width = w * r; tape.height = h * r; } ink.setTransform(r, 0, 0, r, 0, 0); ink.clearRect(0, 0, w, h);
  for (let i = 0; i < n; i += 1) { const u = i / n; if (u > rec) break; ink.fillStyle = again > 0 && u < again ? '#e8a84a' : '#a9ab9f'; const b = level(i) * h * 0.86; ink.fillRect(i * 6, (h - b) / 2, 3, b); }
  lines.forEach((el, i) => el.style.setProperty('--w', ease(part(write, 0.16 + i * 0.2, 0.36 + i * 0.2)).toFixed(3)));
  const show = ease(part(p, 0.46, 0.52)); stage.style.setProperty('--up', ease(part(p, 0.73, 0.82)).toFixed(3)); stage.classList.toggle('filed', p > 0.925);
  // the sheet shrinks into its course, which is measured rather than guessed
  place.style.transform = 'none'; const a = place.getBoundingClientRect(), b = home.getBoundingClientRect(), top = stage.getBoundingClientRect().bottom - spines.offsetHeight;
  const k = 1 + (b.width * 0.62 / a.width - 1) * file, dx = (b.left + b.width / 2 - a.left - a.width / 2) * file, dy = (top + a.height * k * 0.5 + spines.offsetHeight * 0.12 - a.top - a.height / 2) * file - Math.sin(file * Math.PI) * 60;
  place.style.transformOrigin = '50% 50%'; place.style.transform = `translate(${dx}px,${dy + (1 - show) * 90}px) rotate(${(1 - show) * 5 - 7 * Math.sin(file * Math.PI)}deg) scale(${k})`; place.style.opacity = show;
  // the tape and transcript fill the screen until the note needs the room
  const room = stage.clientHeight - intake.offsetTop - 40, big = Math.max(1, Math.min(stage.clientWidth * 0.89 / intake.offsetWidth, room / intake.offsetHeight)), shrink = ease(part(p, 0.45, 0.53));
  intake.style.transform = `translateY(${Math.max(0, room - intake.offsetHeight * big) * 0.4 * (1 - shrink)}px) scale(${big + (1 - big) * shrink})`;
  intake.style.opacity = 1 - 0.55 * part(p, 0.47, 0.53) - 0.45 * part(p, 0.73, 0.78);
}
addEventListener('scroll', queue, { passive: true }); addEventListener('resize', queue); draw(0); queue();
