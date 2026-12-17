const messagesEl = document.getElementById('messages');
const inputEl = document.getElementById('input');
const sendBtn = document.getElementById('send');
const suggestionsEl = document.getElementById('suggestions');
const counterEl = document.getElementById('counter');

inputEl.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && !e.shiftKey) sendMessage();
});

inputEl.addEventListener('input', () => {
    const len = inputEl.value.length;
    counterEl.textContent = `${len} / 500`;
    counterEl.className = 'char-counter';
    if (len > 400) counterEl.className = 'char-counter warning';
    if (len > 475) counterEl.className = 'char-counter danger';
});

// Wire up send button and suggestion chips via addEventListener (no inline onclick)
sendBtn.addEventListener('click', sendMessage);

document.querySelectorAll('.suggestion').forEach(el => {
    el.addEventListener('click', () => ask(el));
});

function ask(el) {
    inputEl.value = el.textContent.replace(/^[^\w]+/, '').trim();
    suggestionsEl.style.display = 'none';
    inputEl.dispatchEvent(new Event('input'));
    sendMessage();
}

function addMessage(text, role) {
    const row = document.createElement('div');
    row.className = `message-row ${role}`;

    if (role === 'agent' || role === 'typing') {
        const av = document.createElement('div');
        av.className = 'message-avatar';
        av.textContent = '⛈️';
        row.appendChild(av);
    }

    const msg = document.createElement('div');
    msg.className = `message ${role}`;
    msg.textContent = text;
    row.appendChild(msg);

    messagesEl.appendChild(row);
    messagesEl.scrollTop = messagesEl.scrollHeight;
    return row;
}

async function sendMessage() {
    const question = inputEl.value.trim();
    if (!question) return;

    suggestionsEl.style.display = 'none';
    addMessage(question, 'user');
    inputEl.value = '';
    counterEl.textContent = '0 / 500';
    counterEl.className = 'char-counter';
    sendBtn.disabled = true;

    const typingRow = addMessage('Indra is checking the weather...', 'typing');

    try {
        const response = await fetch('/ask', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ question })
        });

        const data = await response.json();
        typingRow.remove();

        if (response.ok) {
            addMessage(data.answer, 'agent');
        } else if (response.status === 429) {
            addMessage("You're moving fast! Give me a moment to catch my breath, then try again. ⚡", 'agent');
        } else {
            addMessage("Hmm, something went wrong on my end. Try again in a moment!", 'agent');
        }

    } catch (err) {
        typingRow.remove();
        addMessage("I lost connection to the sky. Check your network and try again!", 'agent');
    }

    sendBtn.disabled = false;
    inputEl.focus();
}