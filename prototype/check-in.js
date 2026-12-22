'use strict';

// Keep unfinished agreements in this tab only, separate from shared memory.
let reviewDraft;

function checkinView() {
  const done = thisWeek();
  const open = opened();
  const upcoming = open.filter(t => (t.due && daysLeft(t.due) <= 7) || t.phase === 3)
    .sort((a,b) => (a.due || 'z').localeCompare(b.due || 'z'));
  const available = open.filter(t => !t.owner);
  const steps = [['Celebrate',2], ['Look ahead',3], ['Share the load',3], ['Wrap up',2]];
  const checked = board.checkins.some(c => recent(c.at));
  const finished = checkStep === steps.length;
  const week = formatDate(dayOffset(-6)) + ' – ' + formatDate(dayOffset(0));
  const agenda = `<aside class="surface review-agenda" aria-label="Check-in agenda">
    <div class="between"><h2>Our agenda</h2><small>${icon('clock-3',15)} 10 min</small></div>
    ${steps.map(([name,time],i) => `<button data-action="ritual-step" data-id="${i}" aria-label="${name}, ${time} min"
        ${checkStep===i ? 'aria-current="step"' : ''}>
        <span>${i < checkStep ? icon('check',16) : i+1}</span>
        <b>${name}</b><small>${time} min</small></button>`).join('')}
  </aside>`;
  let title, prompt, content;
  switch (checkStep) {
    case 0:
      title = done.length ? `${done.length} ${done.length===1?'thing':'things'} off your minds` : 'What went well?';
      prompt = done.length ? 'What made your week easier? Send a little thanks with a heart.'
        : 'Think of something you noticed or planned together, even if it’s still in progress.';
      content = done.slice(0,3).map(historyRow).join('') +
        (done.length>3 ? `<button class="link" data-action="history">See all completed tasks</button>` : '');
      break;
    case 1:
      title = 'What needs attention?';
      prompt = 'Check upcoming dates and follow-ups. If anything’s stuck, open it to agree on a next step.';
      content = list(upcoming,'Nothing due in the next seven days.');
      break;
    case 2:
      title = 'Who takes what?';
      prompt = available.length ? 'These tasks need an owner. Tap the hand to take one, or open a task to share the steps.'
        : 'Each task has an owner. Open one to change who plans, does or follows up.';
      content = list(available.length ? available : open, 'Everything’s taken care of.');
      break;
    case 3: {
      const draft = reviewDraft?.board === board && reviewDraft.by === board.me ? reviewDraft : {};
      title = 'Anything to remember?';
      prompt = 'If you agreed on a new routine or a budget, you can keep it here for next time.';
      content = `<div class="review-note">
        <label for="review-text">Add to shared memory (optional)</label>
        <textarea id="review-text" rows="3" maxlength="400" placeholder="We’ll check the smoke alarms every spring.">${esc(draft.text)}</textarea>
        <label class="row">Area <select id="review-area">${options(areaPairs(),draft.area || 'home')}</select></label>
        <small>When you finish, both of you can see this note in the selected area.</small>
      </div>`;
      break;
    }
    default:
      title = 'You’ve checked in together';
      prompt = 'Take a moment for yourselves. Your next check-in is in a week.';
      content = `<p class="review-streak row">${icon('calendar-heart',22)} ${6+Number(checked)}-week streak</p>`;
  }
  const controls = finished ? '<a href="#today" class="btn primary">Back to today</a>' :
    `<button class="btn primary" data-action="${checkStep===3 ? 'ritual-finish' : 'ritual-step'}" data-id="${checkStep+1}">
      ${checkStep===3 ? 'Finish check-in' : 'Next'}${icon(checkStep===3?'check':'arrow-right',18)}</button>`;
  return `${pageIntro(week,'Weekly check-in')}
    <div class="dashboard review">
      ${agenda}
      <section class="surface review-step">
        <small>${finished ? 'Check-in complete' : `Step ${checkStep+1} of 4 · ${steps[checkStep][0]}`}</small>
        <h2 tabindex="-1" id="review-title">${title}</h2>
        <p>${prompt}</p>
        ${content}
        <div class="between review-controls">
          ${checkStep && !finished ? `<button class="btn" data-action="ritual-step" data-id="${checkStep-1}">Back</button>` : ''}
          ${controls}
        </div>
      </section>
    </div>`;
}

function checkinAction(action,id) {
  if (action === 'ritual-step') {
    if (checkStep===3) {
      reviewDraft = {board, by:board.me, text:$('#review-text').value, area:$('#review-area').value};
    }
    checkStep = Number(id);
    render();
  } else if (action === 'ritual-finish' && checkStep===3) {
    const text = $('#review-text').value.trim();
    if (text) {
      board.memories.unshift({id:uid(), area:$('#review-area').value, text, by:board.me, source:'Weekly check-in'});
      record('Saved a memory from the weekly check-in');
    }
    board.checkins.unshift({at:Date.now(), by:board.me});
    record('Finished the weekly check-in');
    reviewDraft = undefined;
    checkStep = 4;
    update();
    if (text) toast('Added to shared memory');
  }
  window.scrollTo(0,0);
  $('#review-title').focus({preventScroll:true});
}
