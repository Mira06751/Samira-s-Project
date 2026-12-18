// ===== Dark mode (lesson 2) =====
const button = document.querySelector('#theme');

if (localStorage.getItem('theme') === 'dark') {
  document.body.classList.add('dark');
}

button.addEventListener('click', () => {
  document.body.classList.toggle('dark');
  const isDark = document.body.classList.contains('dark');
  localStorage.setItem('theme', isDark ? 'dark' : 'light');
});

const year = document.querySelector('#year');
year.textContent = new Date().getFullYear();

// ===== Task 2: projects as data =====
// Every object has title, text, tag (+ img for the picture).
// The tag must match a button's data-tag in index.html exactly.
const projects = [
  { title: 'Iceland presentation',   text: 'Tourism course project about Iceland.',        tag: 'study',    img: 'project1.svg' },
  { title: 'Venice wedding package', text: 'Travel package presentation for a class.',     tag: 'study',    img: 'project2.svg' },
  { title: 'Hotel concept',          text: 'Idea for a small boutique hotel in Tashkent.', tag: 'business', img: 'project3.svg' },
  { title: 'Travel photos',          text: 'Photos of cities and food from my trips.',     tag: 'hobby',    img: 'hobby.svg' },
];

// ===== Task 3: JavaScript builds the cards =====
const list = document.querySelector('.cards');

function showProjects(items) {
  list.innerHTML = items.map(p => `
    <article class="card">
      <img src="${p.img}" ${p.img.startsWith('hobby') ? 'width="160" height="110"' : 'width="240" height="140"'} loading="lazy" alt="Illustration for ${p.title}">
      <h3>${p.title}</h3>
      <p>${p.text}</p>
      <span class="tag">${p.tag}</span>
    </article>`).join('');
}

showProjects(projects);

// ===== Task 4 + 5: filter buttons, active button =====
const buttons = document.querySelectorAll('.filters button');

buttons.forEach(btn => {
  btn.addEventListener('click', () => {
    const tag = btn.dataset.tag;
    const result = tag === 'all'
      ? projects
      : projects.filter(p => p.tag === tag);

    console.log(result);            // look at the Console: what did the filter return?
    showProjects(result);

    buttons.forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
  });
});

// Bonus: "All" is highlighted when the page opens
document.querySelector('.filters [data-tag="all"]').classList.add('active');

// ===== Task 7 + 8: contact form =====
const form = document.querySelector('#contact-form');
const note = document.querySelector('#form-note');

form.addEventListener('submit', async (event) => {
  event.preventDefault();                       // don't leave the page

  const text = form.message.value.trim();
  if (text.length < 10) {
    note.textContent = 'Please write at least 10 characters.';
    return;                                     // stop here
  }

  if (form.action.includes('YOUR_ID')) {        // Formspree not set up yet
    note.textContent = 'Set your Formspree link in the form action first.';
    return;
  }

  note.textContent = 'Sending…';
  try {
    const response = await fetch(form.action, {
      method: 'POST',
      body: new FormData(form),
      headers: { Accept: 'application/json' },
    });

    if (response.ok) {
      note.textContent = 'Thanks! I will reply soon.';
      form.reset();
    } else {
      note.textContent = 'Something went wrong. Try again.';
    }
  } catch (error) {
    note.textContent = 'Something went wrong. Try again.';
  }
});
