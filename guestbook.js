const API = 'http://localhost:3000/api';
const list = document.querySelector('#guestbook-list');
const form = document.querySelector('#guestbook-form');
const note = document.querySelector('#gb-note');

async function loadMessages() {
  try {
    const res = await fetch(`${API}/messages`);
    const rows = await res.json();
    list.replaceChildren(...rows.map(renderMessage));
    if (rows.length === 0) list.textContent = 'No messages yet.';
  } catch {
    list.textContent = 'The guestbook server is offline.';
  }
}

function renderMessage(m) {
  const item = document.createElement('article');
  const who = document.createElement('h3');
  const text = document.createElement('p');
  who.textContent = m.author;
  text.textContent = m.message;
  item.append(who, text);
  return item;
}

form.addEventListener('submit', async (event) => {
  event.preventDefault();
  note.textContent = 'Sending…';
  try {
    const res = await fetch(`${API}/messages`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        author: form.elements.author.value,
        message: form.elements.message.value,
      }),
    });
    const body = await res.json();
    note.textContent = res.status === 201
      ? 'Thanks! It will appear after approval.'
      : body.error;
    if (res.ok) form.reset();
  } catch {
    note.textContent = 'The guestbook server is offline.';
  }
});

loadMessages();