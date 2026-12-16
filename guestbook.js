import { api } from './api.js';

const list = document.querySelector('#guestbook-list');
const form = document.querySelector('#guestbook-form');
const note = document.querySelector('#gb-note');
const sendButton = form.querySelector('button');
const authForm = document.querySelector('#auth-form');
const authNote = document.querySelector('#auth-note');
const userBox = document.querySelector('#user-box');
const userName = document.querySelector('#user-name');
const logoutButton = document.querySelector('#logout');

let token = localStorage.getItem('token');
let me = null;

function explain(err) {
  return err.status === 500 ? `Something went wrong (code ${err.errorId}).` : err.message;
}

function showState() {
  authForm.hidden = Boolean(me);
  userBox.hidden = !me;
  form.hidden = !me;
  userName.textContent = me ? `Logged in as ${me.username}` : '';
}

async function loadMe() {
  me = null;
  if (token) {
    try {
      me = await api('me', { token });
    } catch (err) {
      if (err.status === 401) { // the server says: this token is dead
        token = null;
        localStorage.removeItem('token');
      } else {
        console.warn('me:', err.message); // status 0: keep the token
      }
    }
  }
  showState();
}

async function loadMessages() {
  list.textContent = 'Loading...';
  try {
    const rows = await api('messages');
    if (rows.length === 0) {
      list.textContent = 'No messages yet.';
      return;
    }
    list.replaceChildren(...rows.map(renderMessage));
  } catch (err) {
    const text = document.createElement('p');
    text.textContent = explain(err);
    const retry = document.createElement('button');
    retry.textContent = 'Try again';
    retry.addEventListener('click', loadMessages);
    list.replaceChildren(text, retry);
  }
}

function renderMessage(m) {
  const item = document.createElement('article');
  const who = document.createElement('h3');
  const text = document.createElement('p');
  who.textContent = m.username;
  text.textContent = m.message;
  item.append(who, text);
  if (me && me.username === m.username) {
    const del = document.createElement('button');
    del.textContent = 'Delete';
    del.addEventListener('click', () => deleteMessage(m.id, del));
    item.append(del);
  }
  return item;
}

async function deleteMessage(id, button) {
  button.disabled = true;
  try {
    await api(`messages/${id}`, { method: 'DELETE', token });
    loadMessages();
  } catch (err) {
    note.textContent = explain(err);
    button.disabled = false;
  }
}

form.addEventListener('submit', async (event) => {
  event.preventDefault();
  sendButton.disabled = true; // no double clicks while waiting
  note.textContent = 'Sending...';
  try {
    await api('messages', { method: 'POST', token,
      body: { message: form.elements.message.value } });
    form.reset();
    note.textContent = 'Posted!';
    loadMessages();
  } catch (err) {
    note.textContent = err.status === 401 ? 'Please log in again.' : explain(err);
  } finally {
    sendButton.disabled = false;
  }
});

authForm.addEventListener('submit', async (event) => {
  event.preventDefault();
  const data = { username: authForm.elements.username.value,
                 password: authForm.elements.password.value };
  const button = event.submitter; // Log in or Register
  button.disabled = true;
  authNote.textContent = '';
  try {
    if (button.value === 'register') {
      await api('register', { method: 'POST', body: data });
    }
    const body = await api('login', { method: 'POST', body: data });
    token = body.token;
    localStorage.setItem('token', token);
    authForm.reset();
    await loadMe();
    loadMessages();
  } catch (err) {
    authNote.textContent = explain(err);
  } finally {
    button.disabled = false;
  }
});

logoutButton.addEventListener('click', async () => {
  logoutButton.disabled = true;
  try {
    await api('logout', { method: 'POST', token });
  } catch (err) {
    console.warn('logout:', err.message);
  } finally {
    logoutButton.disabled = false;
  }
  token = null;
  localStorage.removeItem('token');
  note.textContent = '';
  await loadMe();
  loadMessages();
});

await loadMe();
loadMessages();
